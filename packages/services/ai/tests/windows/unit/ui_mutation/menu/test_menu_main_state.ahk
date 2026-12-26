; tests/unit/ai/ui_mutation/test_menu_main_state.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main state and publication
; DESCRIPTION:
; The build hold, the coordinator owner, the narrow IA row swap, the health dot
; title and the configuration graying of ai/ui/menu/menu_main.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Hold and coordinator ====
; ====================================
; ====================================

_MNU_HeldMatrix() {
	_MNU_Run(Body)
	Body(S) {
		global _LifecycleLatestTransition
		Cases := [
			[true, {phase: "suspend", finished: false}, 1, "a pause in flight holds"],
			[false, {phase: "suspend", finished: false}, 0, "an unsuspended driver holds nothing"],
			[true, {phase: "resume", finished: false}, 0, "a resume holds nothing"],
			[true, {phase: "suspend", finished: true}, 0, "a settled pause builds"],
			[true, 0, 0, "no transition object holds nothing"]]
		for Vec in Cases {
			Suspend(Vec[1])
			_LifecycleLatestTransition := Vec[2]
			AssertEqual(Vec[3], _LLM_Menu_BuildHeld(), Vec[4])
		}
		_LifecycleLatestTransition := unset
		Suspend(true)
		AssertEqual(0, _LLM_Menu_BuildHeld("ignored"), "no published transition holds nothing")
	}
}
Test("menu mutation: a build is held only while a pause transition is in flight", _MNU_HeldMatrix)

_MNU_ReportBuildError() {
	_MNU_Run(Body)
	Body(S) {
		_LLM_Menu_ReportBuildError({Message: "boom", File: "f.ahk", Line: 42})
		Errors := S.Level("error")
		AssertEqual(1, Errors.Length)
		AssertEqual("LLM", Errors[1][2])
		AssertTrue(InStr(Errors[1][3], "remains pending") > 0)
		AssertEqual("boom", Errors[1][4])
		AssertEqual("f.ahk", Errors[1][5])
		AssertEqual(42, Errors[1][6])
	}
}
Test("menu mutation: a failed build is reported with its message and origin", _MNU_ReportBuildError)

_MNU_CoordinatorOwner() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_MenuBuildCoordinator
		_LLM_MenuBuildCoordinator := 0
		Critical("Off")
		First := _LLM_Menu_GetBuildCoordinator()
		AssertEqual(0, A_IsCritical, "the caller's Critical state is restored")
		AssertTrue(First is LLMMenuBuildCoordinator)
		AssertTrue(First == _LLM_MenuBuildCoordinator, "the owner is published")
		AssertTrue(First.BuildFn == LLM_Menu_Build)
		AssertTrue(First.IsSuspendedFn == _LLM_Menu_BuildHeld)
		AssertTrue(First.ErrorFn == _LLM_Menu_ReportBuildError)
		Critical("On")
		AssertTrue(_LLM_Menu_GetBuildCoordinator() == First, "one owner for the session")
		AssertTrue(A_IsCritical != 0, "a Critical caller stays Critical")
		Critical("Off")
	}
}
Test("menu mutation: the build coordinator is created once with the menu owners", _MNU_CoordinatorOwner)

_MNU_RequestAndService() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_MenuBuildCoordinator
		State := {Held: 0, Builds: 0}
		_LLM_MenuBuildCoordinator := LLMMenuBuildCoordinator(
			() => (State.Builds += 1, 1), () => State.Held, 0)
		AssertTrue(LLM_Menu_RequestBuild("boot"))
		AssertEqual(1, State.Builds)
		AssertEqual("boot", _LLM_MenuBuildCoordinator.LatestReason)
		State.Held := 1
		AssertFalse(LLM_Menu_RequestBuild(), "a held request reports that nothing was built")
		AssertEqual("unspecified", _LLM_MenuBuildCoordinator.LatestReason)
		AssertFalse(LLM_Menu_ServiceBuilds(), "service stays held")
		State.Held := 0
		AssertEqual(1, State.Builds)
		AssertTrue(LLM_Menu_ServiceBuilds())
		AssertEqual(2, State.Builds, "service builds the pending request")
	}
}
Test("menu mutation: requests and service go through the one coordinator", _MNU_RequestAndService)





; ================================
; ================================
; ======= 2/ Publication =========
; ================================
; ================================

_MNU_PreparedRootCurrent() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu_Handle
		Child := Menu(), Other := Menu()
		_LLM_Menu_Handle := Child
		Seen := {Calls: 0}
		Ticket(Value) => (*) => (Seen.Calls += 1, Value)
		AssertTrue(_LLM_Menu_PreparedRootCurrent(Child, Ticket(1)))
		for Refused in [0, 2, "1", 1.0, "", true == false]
			AssertFalse(_LLM_Menu_PreparedRootCurrent(Child, Ticket(Refused)), "ticket " . Refused)
		Before := Seen.Calls
		AssertFalse(_LLM_Menu_PreparedRootCurrent(Other, Ticket(1)), "a superseded child")
		AssertFalse(_LLM_Menu_PreparedRootCurrent(Map(), Ticket(1)), "not a menu")
		AssertEqual(Before, Seen.Calls, "a refused candidate never consumes the ticket")
		AssertFalse(_LLM_Menu_PreparedRootCurrent(Child, 0), "no authorizer")
		AssertFalse(_LLM_Menu_PreparedRootCurrent(Child, (*) => (_LLM_Menu_Handle := Other, 1)),
			"a child replaced while authorizing is refused")
		_LLM_Menu_Handle := Map()
		AssertFalse(_LLM_Menu_PreparedRootCurrent(Map(), Ticket(1)))
	}
}
Test("menu mutation: the prepared root needs its exact child and an exact 1 ticket", _MNU_PreparedRootCurrent)

_MNU_PublishRoot() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu_Handle
		Child := Menu(), Other := Menu()
		_LLM_Menu_Handle := Child
		Seen := {Swap: 1, Init: [], Swaps: 0, Current: []}
		S.Stub(_LLM_Menu_ReplacePublishedRow, (Sub, Fn) => (Seen.Swaps += 1, Seen.Swap))
		S.Stub(initMenu, (Args*) => (Seen.Init := Args, "published"))
		S.Stub(_LLM_Menu_PreparedRootCurrent, (Sub, Fn) => (Seen.Current := [Sub, Fn], 1))
		Ticket := (*) => 1
		AssertFalse(_LLM_Menu_PublishRoot(Map(), Ticket), "not a menu")
		AssertFalse(_LLM_Menu_PublishRoot(Other, Ticket), "not the current child")
		AssertEqual(0, Seen.Swaps)
		for Result in [1, 0] {
			Seen.Swap := Result
			AssertEqual(Result, _LLM_Menu_PublishRoot(Child, Ticket), "the row swap answers")
		}
		AssertEqual(0, Seen.Init.Length, "a swapped or refused row never re-stages the root")
		Seen.Swap := -1
		AssertEqual("published", _LLM_Menu_PublishRoot(Child, Ticket))
		AssertEqual(3, Seen.Init.Length)
		AssertFalse(Seen.Init[2], "the root is not globals-only")
		AssertTrue(Seen.Init[3] == Child, "the prebuilt child is attached")
		Seen.Init[1].Call()
		AssertTrue(Seen.Current[1] == Child && Seen.Current[2] == Ticket,
			"the root fence re-checks the child and ticket")
	}
}
Test("menu mutation: publishing swaps the IA row or re-stages the root", _MNU_PublishRoot)

; Stubs the tray root: Rows are captions, Handles tells which rows own a child.
_MNU_Tray(S, Rows, Handles, Current) {
	T := {Pending: false, Current: Current, Title: "IA", Order: [], Rebound: [], Asked: []}
	S.Stub(_TrayRootFirstPublicationPending, () => T.Pending)
	S.Stub(LLM_Menu_TrayTitle, () => T.Title)
	S.Stub(TrayMenuItemCount, (M) => Rows.Length)
	S.Stub(TrayMenuItemCaption, (M, Position) => Rows[Position + 1])
	S.Stub(TrayMenuSubmenuHandle, (Handle, Position) => (T.Asked.Push(Position), Handles.Get(Position, 0)))
	S.Stub(_LLM_Menu_PreparedRootCurrent, (Sub, Fn) => (T.Order.Push("current"), T.Current))
	S.Stub(MenuDispatcher_BeginReplacement, () => T.Order.Push("begin"))
	S.Stub(TrayMenuRebindSubmenu, (M, Label, Sub) => (T.Order.Push("rebind"), T.Rebound := [M, Label, Sub]))
	S.Stub(MenuPopulation_Publish, (M) => T.Order.Push("publish:" . (M == A_TrayMenu)))
	S.Stub(MenuDispatcher_PruneMenu, (M) => T.Order.Push("prune:" . (M == A_TrayMenu)))
	return T
}

_MNU_Join(Items) {
	Out := ""
	for Item in Items
		Out .= (A_Index > 1 ? "," : "") . Item
	return Out
}

_MNU_ReplacePublishedRow() {
	_MNU_Run(Body)
	Body(S) {
		Child := Menu()
		T := _MNU_Tray(S, ["First", "IA", "IA", "Last"], Map(0, 7, 1, 7, 2, 7), 1)
		Critical("Off")
		AssertEqual(1, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1))
		AssertEqual(0, A_IsCritical, "Critical is restored")
		AssertEqual("1", _MNU_Join(T.Asked), "the first row with the title, by zero-based position")
		AssertEqual("current,begin,rebind,publish:1,prune:1", _MNU_Join(T.Order))
		AssertTrue(T.Rebound[1] == A_TrayMenu && T.Rebound[3] == Child)
		AssertEqual("IA", T.Rebound[2])
		AssertEqual(1, S.Level("debug").Length)

		T.Order := [], T.Current := 0
		AssertEqual(0, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1), "a refused fence")
		AssertEqual("current", _MNU_Join(T.Order), "a refused swap touches nothing")

		T.Order := [], T.Current := 1, T.Pending := true
		AssertEqual(-1, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1), "first publication pending")
		T.Pending := false, T.Title := "Absent"
		AssertEqual(-1, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1), "no row carries the title")
		T.Title := "Last"
		AssertEqual(-1, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1), "the row has no submenu")
		AssertEqual("", _MNU_Join(T.Order))
		T.Title := "First"
		AssertEqual(1, _LLM_Menu_ReplacePublishedRow(Child, (*) => 1), "position zero is a row")
	}
}
Test("menu mutation: the published IA row is swapped only when found and authorized", _MNU_ReplacePublishedRow)





; =================================
; =================================
; ======= 3/ Tray title dot =======
; =================================
; =================================

_MNU_TrayTitleDot() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		Ready := {Value: 1, Throws: false}
		Dots := Map("ready", "G", "warming", "Y", "unreachable", "R")
		Entries := {Value: [0, Map("id", "other", "health_dot", Map("ready", "X")),
			Map("id", "llm", "health_dot", Dots), Map("id", "llm", "health_dot", Map("ready", "Z"))]}
		S.Stub(MenuManifest_LoadTopLevel, () => Entries.Value)
		S.Stub(_LLM_Menu_BackendIsReadyForUse, () => Ready.Throws ? _MNU_Throw() : Ready.Value)
		Title := t("menu.llm.title")
		Suspend(false)
		_LLM_Menu := Map("enabled", true, "last_health_status", "ok")
		AssertEqual(Title . " G", LLM_Menu_TrayTitle(), "ready, from the first llm entry only")
		Ready.Value := 0
		AssertEqual(Title . " Y", LLM_Menu_TrayTitle(), "reachable but not usable")
		Ready.Throws := true
		AssertEqual(Title . " Y", LLM_Menu_TrayTitle(), "an unreadable backend is never ready")
		Ready.Throws := false, Ready.Value := 1
		_LLM_Menu["last_health_status"] := "ko"
		AssertEqual(Title . " R", LLM_Menu_TrayTitle())
		_LLM_Menu["last_health_status"] := "ok"
		Dots["ready"] := ""
		AssertEqual(Title, LLM_Menu_TrayTitle(), "an empty glyph adds no space")
		Dots.Delete("ready")
		AssertEqual(Title, LLM_Menu_TrayTitle(), "a missing state adds nothing")
		Dots["ready"] := "G"
		Entries.Value := [Map("id", "llm")]
		AssertEqual(Title, LLM_Menu_TrayTitle(), "a row without dots")
		Entries.Value := [Map("id", "metrics", "health_dot", Dots)]
		AssertEqual(Title, LLM_Menu_TrayTitle(), "no llm row")
		Entries.Value := [Map("id", "llm", "health_dot", Dots)]
		_LLM_Menu["enabled"] := false
		AssertEqual(Title, LLM_Menu_TrayTitle(), "no dot while off")
		_LLM_Menu["enabled"] := true
		Suspend(true)
		AssertEqual(Title, LLM_Menu_TrayTitle(), "no dot while suspended")
		Suspend(false)
		_LLM_Menu.Delete("last_health_status")
		AssertEqual(Title, LLM_Menu_TrayTitle(), "no dot before a first probe")
		_LLM_Menu := "not a map"
		AssertEqual(Title, LLM_Menu_TrayTitle())
		_LLM_Menu := Map("last_health_status", "ok")
		AssertEqual(Title, LLM_Menu_TrayTitle(), "a state without the switch is off")
	}
}
Test("menu mutation: the AI title carries the dot of the exact health state", _MNU_TrayTitleDot)

_MNU_Throw() {
	throw Error("injected failure")
}





; ==========================================
; ==========================================
; ======= 4/ Configuration graying =========
; ==========================================
; ==========================================

_MNU_StateGetterValues() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := {Persist: 1, Newer: 1, Older: 0}
		S.Stub(ConfigFullStateCanPersist, () => C.Persist)
		S.Stub(ConfigNewerSchemaReadOnly, () => C.Newer)
		S.Stub(ConfigOlderSchemaReadOnly, () => C.Older)
		_LLM_Menu := Map("enabled", false)
		G := _LLM_Menu_StateGetters()
		AssertEqual(5, G.Count)
		for Vec in [[false, false, 1, 1], [false, true, 1, 1], [true, false, 1, 0], [true, true, 1, 1],
				[false, true, 0, 0]] {
			Suspend(Vec[1]), _LLM_Menu["enabled"] := Vec[2], C.Persist := Vec[3]
			AssertEqual(Vec[4], G["llm_toggle_ready"].Call() ? 1 : 0,
				"toggle: paused=" . Vec[1] . " on=" . Vec[2] . " writable=" . Vec[3])
			AssertEqual(Vec[2] ? 1 : 0, G["llm_enabled"].Call() ? 1 : 0)
			AssertEqual(Vec[3], G["llm_scope_ready"].Call(), "the restore follows the writer alone")
		}
		AssertEqual(1, G["config_newer_schema"].Call())
		AssertEqual(0, G["config_older_schema"].Call())
		C.Newer := 0, C.Older := 1
		AssertEqual(0, G["config_newer_schema"].Call())
		AssertEqual(1, G["config_older_schema"].Call())
	}
}
Test("menu mutation: the state getters read the switch, pause and writer", _MNU_StateGetterValues)

_MNU_ConfigBlockReasons() {
	_MNU_Run(Body)
	Body(S) {
		global ConfigurationFile
		C := {Refusal: "", Newer: 0, Older: 0, Paths: []}
		S.Stub(TOML_WriteRefusal, (Path) => (C.Paths.Push(Path), C.Refusal))
		S.Stub(ConfigNewerSchemaReadOnly, () => C.Newer)
		S.Stub(ConfigOlderSchemaReadOnly, () => C.Older)
		C.Refusal := "locked"
		ConfigurationFile := unset
		AssertEqual("", _LLM_Menu_ConfigBlockReason(), "no configuration file")
		ConfigurationFile := ""
		AssertEqual("", _LLM_Menu_ConfigBlockReason())
		ConfigurationFile := 5
		AssertEqual("", _LLM_Menu_ConfigBlockReason())
		AssertEqual(0, C.Paths.Length, "no destination is never probed")
		ConfigurationFile := "0"
		AssertEqual("menu.llm.save_unavailable", _LLM_Menu_ConfigBlockReason(), "a relative name is a destination")
		C.Paths := []
		ConfigurationFile := "X:\c.toml"
		AssertEqual("menu.llm.save_unavailable", _LLM_Menu_ConfigBlockReason())
		AssertEqual("X:\c.toml", C.Paths[1])
		C.Older := 1
		AssertEqual("menu.read_only.older_schema", _LLM_Menu_ConfigBlockReason())
		C.Newer := 1
		AssertEqual("menu.read_only.newer_schema", _LLM_Menu_ConfigBlockReason(), "newer wins")
		C.Refusal := ""
		AssertEqual("", _LLM_Menu_ConfigBlockReason(), "a writable file names no cause")
	}
}
Test("menu mutation: the configuration cause is named only for a refused write", _MNU_ConfigBlockReasons)

_MNU_GreyParents() {
	_MNU_Run(Body)
	Body(S) {
		C := {Reason: "why"}
		S.Stub(_LLM_Menu_ConfigBlockReason, () => C.Reason)
		Parent := Map()
		_LLM_Menu_GreyParentForConfig(Parent, true)
		AssertEqual(0, Parent.Count, "already grayed for another reason")
		C.Reason := ""
		_LLM_Menu_GreyParentForConfig(Parent, false)
		AssertEqual(0, Parent.Count, "nothing to name")
		C.Reason := "why"
		_LLM_Menu_GreyParentForConfig(Parent, false)
		AssertTrue(Parent["disabled"])
		AssertEqual("why", Parent["disabled_reason_key"])

		Rows := [7, Map("label", "info"), Map("submenu", 1), Map("submenu", 2)]
		AssertTrue(_LLM_Menu_GreyConfigParents("llm_profile", Rows, false) == Rows)
		AssertFalse(Rows[2].Has("disabled"), "a row without child is left alone")
		AssertTrue(Rows[3]["disabled"] && Rows[4]["disabled"], "every parent is grayed")
		Kept := [Map("submenu", 1)]
		AssertTrue(_LLM_Menu_GreyConfigParents("llm_model", Kept, false) == Kept)
		AssertFalse(Kept[1].Has("disabled"), "only the profile parent takes the cause")
		_LLM_Menu_GreyConfigParents("llm_profile", Kept, true)
		AssertFalse(Kept[1].Has("disabled"), "grayed-off parents keep their plain graying")
		AssertEqual("text", _LLM_Menu_GreyConfigParents("llm_profile", "text", false))
	}
}
Test("menu mutation: only an enabled profile parent takes the configuration cause", _MNU_GreyParents)

_MNU_Nested(Depth, Leaf) {
	Rows := [Leaf]
	Loop Depth - 1
		Rows := [Map("items", Rows)]
	return Rows
}

_MNU_GuardedRows() {
	_MNU_Run(Body)
	Body(S) {
		C := {Reason: "", Ran: []}
		S.Stub(_LLM_Menu_ConfigBlockReason, () => C.Reason)
		Original := (A, B) => (C.Ran.Push(A . "/" . B), "done")
		Rows := [3, Map("action", Original), Map("action", "text"), Map("label", "x")]
		AssertTrue(_LLM_Menu_GuardConfigRows(Rows) == Rows)
		AssertFalse(Rows[2]["action"] == Original, "the action is wrapped")
		AssertEqual("text", Rows[3]["action"], "a non-callable action is left alone")
		AssertFalse(Rows[4].Has("action"))
		AssertEqual("done", Rows[2]["action"].Call("n", 2))
		AssertEqual("n/2", C.Ran[1])
		C.Reason := "menu.llm.save_unavailable"
		AssertFalse(Rows[2]["action"].Call("n", 2), "a refused click returns false")
		AssertEqual(1, C.Ran.Length, "a refused click does not run")
		Warnings := S.Level("warn")
		AssertEqual(1, Warnings.Length)
		AssertEqual("menu.llm.save_unavailable", Warnings[1][4])

		Eight := Map("action", Original), Nine := Map("action", Original)
		_LLM_Menu_GuardConfigRows(_MNU_Nested(8, Eight))
		_LLM_Menu_GuardConfigRows(_MNU_Nested(9, Nine))
		AssertFalse(Eight["action"] == Original, "the eighth level is guarded")
		AssertTrue(Nine["action"] == Original, "the walk stops past eight levels")
		AssertEqual("s", _LLM_Menu_GuardConfigRows("s"))
	}
}
Test("menu mutation: retained native clicks re-check the configuration cause", _MNU_GuardedRows)





; =====================================
; =====================================
; ======= 5/ Row declarations =========
; =====================================
; =====================================

_MNU_DeclaredMaps() {
	Builders := _LLM_Menu_GroupBuilders()
	AssertEqual(5, Builders.Count)
	for Id, Fn in Map("llm_trigger", LLM_Menu_BuildTriggerMenu, "llm_display", LLM_Menu_BuildDisplayMenu,
			"llm_navigation", LLM_Menu_BuildNavMenu, "llm_generation_settings", LLM_Menu_BuildGenerationMenu,
			"llm_ollama_runtime", LLM_Menu_BuildOllamaRuntimeMenu)
		AssertTrue(Builders[Id] == Fn, Id)
	Fallback := _LLM_MenuLayout_Fallback()
	Ids := ""
	for Row in Fallback {
		Ids .= Row["id"] . " "
		AssertTrue(Row["disabled_when_off"], Row["id"])
	}
	AssertEqual("llm_model llm_profile llm_trigger llm_generation_settings llm_display llm_navigation llm_ollama_runtime ", Ids)
	; The manifest rows of this platform that declare the graying policy, in order.
	Expected := []
	for Entry in _MR_GetMenuDef("llm_menu") {
		if Entry is Map && _MR_IsForAhk(Entry) && Entry.Has("disabled_when_off")
			Expected.Push(Entry)
	}
	Rows := _LLM_MenuLayout_Rows()
	AssertEqual(Expected.Length, Rows.Length)
	for Index, Row in Rows
		AssertEqual(Expected[Index]["id"], Row["id"])
	AssertTrue(_LLM_MenuLayout_Rows() == Rows, "cached for the session")
}
Test("menu mutation: group builders and the layout rows name the declared owners", _MNU_DeclaredMaps)

_MNU_ScopeCommandMap() {
	_MNU_Run(Body)
	Body(S) {
		S.Record(_LLM_ApplyScope, "apply", "receipt")
		Options := Map("path", "p")
		Commands := _LLM_ScopeCommands(Options)
		AssertEqual(1, Commands.Count)
		AssertEqual("receipt", Commands[MenuCommand.SCOPE_RESTORE].Call("label", 1, 0))
		AssertEqual("recommended", S.Calls[1][2])
		AssertTrue(S.Calls[1][3] == Options)
		_LLM_ScopeCommands()[MenuCommand.SCOPE_RESTORE].Call()
		AssertTrue(S.Calls[2][3] is Map && S.Calls[2][3].Count == 0, "no options by default")
	}
}
Test("menu mutation: the restore command applies the recommended scope", _MNU_ScopeCommandMap)

_MNU_ProfileParentRows() {
	_MNU_Run(Body)
	Body(S) {
		Root := Map("llm_profile_parent_ahk", [1], "llm_profile_parent_frame_ahk", [2])
		C := {Root: Root, Parent: Map("p", 1), Rows: "parent", Mutate: 0, Group: [], Frame: []}
		S.Stub(_MR_GetManifestRoot, () => C.Root)
		S.Stub(MenuRenderer_GroupRow, (Args*) => (C.Group := Args, C.Parent))
		S.Stub(MenuRenderer_TemplateRows, (Args*) => (C.Frame := Args, _Frame(Args)))
		_Frame(Args) {
			Provided := Args[4]["llm_profile_parent_rows"].Call()
			Result := C.Rows == "parent" ? Provided : C.Rows
			if C.Mutate
				C.Mutate.Call()
			return Result
		}
		Child := Menu()
		Rows := _LLM_Menu_ProfileParentRows(Child, "Cap", false)
		AssertTrue(Rows is Array && Rows.Length == 1 && Rows[1] == C.Parent)
		AssertEqual("llm_profile_parent_ahk", C.Group[1])
		AssertEqual("llm_profile_parent", C.Group[2])
		AssertTrue(C.Group[3] == Child)
		AssertEqual("Cap", C.Group[4]["llm_profile_parent_caption"].Call())
		AssertTrue(C.Group[4]["llm_profile_parent_ready"].Call())
		AssertEqual("llm_profile_parent_frame_ahk", C.Frame[1])
		_LLM_Menu_ProfileParentRows(Child, "Cap", true)
		AssertFalse(C.Group[4]["llm_profile_parent_ready"].Call(), "a disabled parent is not ready")

		Saved := C.Parent
		C.Parent := false
		C.Frame := []
		AssertFalse(_LLM_Menu_ProfileParentRows(Child, "Cap", false), "refused parent")
		AssertEqual(0, C.Frame.Length, "no frame for a refused parent")
		C.Parent := Saved
		for Bad in [false, [], [1, 2]] {
			C.Rows := Bad
			AssertFalse(_LLM_Menu_ProfileParentRows(Child, "Cap", false), "frame shape")
		}
		C.Rows := "parent"
		; A declaration reloaded while the frame is built is refused.
		for Key in ["llm_profile_parent_ahk", "llm_profile_parent_frame_ahk"] {
			C.Root := Root.Clone()
			C.Mutate := _Swap.Bind(Key)
			AssertFalse(_LLM_Menu_ProfileParentRows(Child, "Cap", false), Key . " changed")
		}
		_Swap(Key) {
			C.Root[Key] := ["new"]
		}
		C.Root := Root
		C.Mutate := () => C.Root := Root.Clone()
		AssertFalse(_LLM_Menu_ProfileParentRows(Child, "Cap", false), "the manifest was replaced")
	}
}
Test("menu mutation: the profile parent frame refuses any withdrawn declaration", _MNU_ProfileParentRows)
