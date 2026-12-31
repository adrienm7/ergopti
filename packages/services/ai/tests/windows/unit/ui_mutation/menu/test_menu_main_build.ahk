; tests/unit/ai/ui_mutation/test_menu_main_build.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main row construction
; DESCRIPTION:
; LLM_Menu_BuildSubmenu, LLM_Menu_Build, the row emitter and the layout cache
; of ai/ui/menu/menu_main.ahk, each with its collaborators recorded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Detached submenu =======
; ===================================
; ===================================

; Records what the builder hands the renderer. C controls the warning, the
; layout and the renderer's failure.
_MNU_SubmenuPorts(S) {
	C := {Deps: false, DepsThrows: false, Warning: ["warning row"], Templates: [], Render: 0,
		Fail: false, Captured: [], Scope: Map("scope", 1),
		Layout: [Map("id", "g_off", "type", "group", "disabled_when_off", true),
			Map("id", "g_on", "type", "group", "disabled_when_off", false),
			Map("id", "l_off", "type", "list", "disabled_when_off", true),
			Map("id", "l_on", "disabled_when_off", false)]}
	S.Stub(LLM_Deps_IsReady, () => C.DepsThrows ? _MNU_Throw() : C.Deps)
	S.Stub(_LLM_ScopeCommands, () => C.Scope.Clone())
	S.Stub(_LLM_Menu_StateGetters, () => Map("getter", 1))
	S.Stub(_LLM_Menu_GroupBuilders, () => Map("builder", 1))
	S.Stub(MenuRenderer_TemplateRows, (Args*) => (C.Templates.Push(Args), C.Warning))
	S.Stub(_LLM_MenuLayout_Rows, () => C.Layout)
	S.Stub(_LLM_Menu_EmitCapturedRow, (Args*) => (C.Captured.Push(Args), "rows"))
	S.Stub(MenuRenderer_Build, _Render)
	_Render(Args*) {
		C.Render := Args
		Args[8].Add("row", (*) => 0)
		if C.Fail
			throw Error("renderer failed")
	}
	return C
}

_MNU_SubmenuWiring() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_SubmenuPorts(S)
		S.Record(LLM_Menu_TestPrediction, "test")
		_LLM_Menu := Map("enabled", true, "backend", "api")
		Target := Menu()
		AssertTrue(LLM_Menu_BuildSubmenu(Target) == Target, "the given child is filled and returned")
		R := C.Render
		AssertEqual("llm_menu", R[1])
		AssertEqual("LLM", R[2])
		AssertEqual(1, R[4]["builder"])
		Commands := R[6]
		AssertEqual(1, Commands["scope"], "the scope commands are kept")
		AssertTrue(Commands[MenuCommand.LLM_TOGGLE] == LLM_Menu_OnToggle)
		Commands[MenuCommand.LLM_TEST_PREDICTION].Call("a", 1, 0)
		AssertEqual("test", S.Names())
		AssertEqual(1, R[7]["getter"])
		AssertTrue(R[8] == Target)
		Groups := R[9], Lists := R[5]
		AssertEqual(2, Groups.Count)
		AssertEqual(2, Lists.Count)
		AssertFalse(Groups["g_off"], "nothing is grayed while on")
		AssertFalse(Groups["g_on"])
		AssertEqual(0, C.Templates.Length, "no warning on another backend")
		AssertEqual("rows", Lists["l_off"].Call())
		Lists["l_on"].Call()
		for Index, Id in ["l_off", "l_on"] {
			Bound := C.Captured[Index]
			AssertTrue(Bound[1] == Target && Bound[5] == Target, "the row stays on this child")
			AssertEqual(Id, Bound[2])
			AssertFalse(Bound[3])
			AssertEqual(0, Bound[4].Length)
			AssertEqual("LLM", Bound[6])
		}

		_LLM_Menu["enabled"] := false
		C.Captured := []
		Fresh := LLM_Menu_BuildSubmenu()
		AssertTrue(Fresh is Menu && Fresh != Target, "a new child when none is given")
		AssertTrue(C.Render[8] == Fresh)
		AssertTrue(C.Render[9]["g_off"], "off grays a row that declares it")
		AssertFalse(C.Render[9]["g_on"], "a row that does not declare it stays live")
		C.Render[5]["l_off"].Call()
		C.Render[5]["l_on"].Call()
		AssertTrue(C.Captured[1][3])
		AssertFalse(C.Captured[2][3])
	}
}
Test("menu mutation: the submenu builder hands the renderer the declared owners", _MNU_SubmenuWiring)

_MNU_SubmenuWarning() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_SubmenuPorts(S)
		for Vec in [[true, "ollama", false, false, true], [true, "ollama", true, false, false],
				[true, "ollama", true, true, true], [false, "ollama", false, false, false],
				[true, "api", false, false, false]] {
			_LLM_Menu := Map("enabled", Vec[1], "backend", Vec[2])
			C.Deps := Vec[3], C.DepsThrows := Vec[4], C.Templates := [], C.Captured := []
			LLM_Menu_BuildSubmenu()
			C.Render[5]["l_off"].Call()
			Label := "on=" . Vec[1] . " backend=" . Vec[2] . " ready=" . Vec[3] . " throws=" . Vec[4]
			AssertEqual(Vec[5] ? 1 : 0, C.Templates.Length, Label)
			AssertEqual(Vec[5] ? 1 : 0, C.Captured[1][4].Length, Label)
		}
		_LLM_Menu := Map("enabled", true, "backend", "ollama")
		C.Deps := false, C.DepsThrows := false, C.Templates := []
		LLM_Menu_BuildSubmenu()
		Args := C.Templates[1]
		AssertEqual("llm_install_warning_frame", Args[1])
		AssertTrue(Args[2][MenuCommand.LLM_INSTALL_WARNING] == _LLM_Menu_OnWarningInstallClick)
		C.Warning := false
		Target := Menu()
		AssertThrows(() => LLM_Menu_BuildSubmenu(Target), "a refused warning declaration fails the build")
	}
}
Test("menu mutation: the install warning needs an enabled Ollama that is not ready", _MNU_SubmenuWarning)

_MNU_SubmenuFailure() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_SubmenuPorts(S)
		_LLM_Menu := Map("enabled", true, "backend", "api")
		C.Fail := true
		Thrown := 0
		try LLM_Menu_BuildSubmenu()
		catch as Err
			Thrown := Err
		AssertEqual("renderer failed", Thrown.Message, "the original failure reaches the caller")
		AssertEqual(0, _MNU_Count(C.Render[8]), "a staged child the builder owns is emptied")
		Target := Menu()
		AssertThrows(() => LLM_Menu_BuildSubmenu(Target))
		AssertEqual(1, _MNU_Count(Target), "a caller's child is left to its owner")
	}
}
Test("menu mutation: a failed submenu build empties only its own child", _MNU_SubmenuFailure)





; ======================================
; ======================================
; ======= 2/ Publishing a build ========
; ======================================
; ======================================

_MNU_BuildPorts(S) {
	C := {Staged: 0, Rebuild: true, RebuildArgs: 0, BuildFails: false, TitleFails: false,
		Checks: [], Pruned: [], Swaps: 0}
	S.Stub(LLM_Menu_BuildSubmenu, _Build)
	_Build() {
		if C.BuildFails
			throw Error("staging failed")
		C.Staged := Menu()
		C.Staged.Add("row", (*) => 0)
		return C.Staged
	}
	S.Stub(RebuildTrayMenu, (Args*) => (C.RebuildArgs := Args, C.Rebuild))
	S.Stub(MenuDispatcher_PruneMenu, (M) => C.Pruned.Push(M))
	S.Stub(LLM_Menu_TrayTitle, () => C.TitleFails ? _MNU_Throw() : "IA title")
	S.StubMethod(A_TrayMenu, "Check", (Name) => C.Checks.Push("check:" . Name))
	S.StubMethod(A_TrayMenu, "Uncheck", (Name) => C.Checks.Push("uncheck:" . Name))
	S.Stub(_LLM_Menu_PublishRoot, (Args*) => (C.Swaps += 1, Args))
	return C
}

_MNU_BuildPublishes() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu, _LLM_Menu_Handle, _LLM_Menu_InTray
		C := _MNU_BuildPorts(S)
		for Enabled in [true, false] {
			_LLM_Menu := Map("enabled", Enabled)
			_LLM_Menu_Handle := Menu(), _LLM_Menu_InTray := false
			C.Checks := [], C.Pruned := []
			AssertTrue(LLM_Menu_Build())
			AssertTrue(_LLM_Menu_Handle == C.Staged, "the new child is published")
			AssertTrue(_LLM_Menu_InTray)
			AssertEqual((Enabled ? "check" : "uncheck") . ":IA title", _MNU_Join(C.Checks))
			AssertEqual(1, C.Pruned.Length)
			AssertTrue(C.Pruned[1] == C.Staged)
			AssertEqual(1, _MNU_Count(C.Staged))
		}
		R := C.RebuildArgs
		AssertEqual(5, R.Length)
		AssertEqual(0, R[1])
		AssertTrue(R[3] && R[4])
		AssertTrue(R[5] == C.Staged, "a full rebuild attaches this child")
		Bound := R[2].Call("fence")
		AssertTrue(Bound[1] == C.Staged && Bound[2] == "fence", "the narrow worker swaps this child")
	}
}
Test("menu mutation: a built submenu is published and checked from user intent", _MNU_BuildPublishes)

_MNU_BuildFailures() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu, _LLM_Menu_Handle, _LLM_Menu_InTray
		C := _MNU_BuildPorts(S)
		_LLM_Menu := Map("enabled", true)
		Old := Menu()
		Old.Add("kept", (*) => 0)
		_LLM_Menu_Handle := Old, _LLM_Menu_InTray := false

		C.BuildFails := true
		AssertThrows(() => LLM_Menu_Build())
		AssertTrue(_LLM_Menu_Handle == Old)
		AssertEqual(1, _MNU_Count(Old), "the live tree survives a failed build")

		C.BuildFails := false, C.Rebuild := false
		Thrown := 0
		try LLM_Menu_Build()
		catch as Err
			Thrown := Err
		AssertTrue(InStr(Thrown.Message, "refused the LLM subtree") > 0)
		AssertTrue(_LLM_Menu_Handle == Old, "a refused root restores the old handle")
		AssertFalse(_LLM_Menu_InTray)
		AssertEqual(0, _MNU_Count(C.Staged), "the refused child is emptied")
		AssertEqual(0, C.Pruned.Length)
		AssertEqual(0, C.Checks.Length)

		C.Rebuild := true, C.TitleFails := true
		AssertThrows(() => LLM_Menu_Build())
		AssertTrue(_LLM_Menu_Handle == C.Staged, "a failure after publication keeps the published child")
		AssertEqual(1, _MNU_Count(C.Staged))
	}
}
Test("menu mutation: a failed build leaves the previous tree live", _MNU_BuildFailures)





; =================================
; =================================
; ======= 3/ Row emitter ==========
; =================================
; =================================

_MNU_ModelPorts(S) {
	C := {Caption: "Caption text", Shown: "shown-model", Thinking: false, Button: Map("button", 1),
		Info: [Map("info", 1), Map("info", 2)], Command: 0, Probe: [], Captions: [], Opened: 0, Refreshed: 0,
		Thought: []}
	S.Stub(_LLM_Menu_FireHealthProbe, (Args*) => C.Probe.Push(["health", Args*]))
	S.Stub(_LLM_Menu_FireInstalledTagsProbe, (Args*) => C.Probe.Push(["tags", Args*]))
	S.Stub(_LLM_Menu_ModelDisplayText, () => C.Shown)
	S.Stub(_LLM_Menu_ModelCaptionText, () => C.Caption)
	S.Stub(LLM_ModelSelectorCaption, (Backend, Text) => (C.Captions.Push([Backend, Text]), "built"))
	S.Stub(MenuRenderer_CommandRow, (Args*) => (C.Command := Args, C.Button))
	S.Stub(LLM_ModelBrowser_Show, () => C.Opened += 1)
	S.Stub(LLM_ModelBrowser_Refresh, () => C.Refreshed += 1)
	S.Stub(_LLM_Menu_IsThinkingModel, (Model) => (C.Thought.Push(Model), C.Thinking))
	S.Stub(MenuRenderer_TemplateRows, (Args*) => Args[1] == "llm_thinking_info" ? C.Info : [])
	return C
}

_MNU_EmitModelRow() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_ModelPorts(S)
		_LLM_Menu := Map("backend", "api")
		Target := Menu()
		Rows := _LLM_Menu_EmitRow(Target, "llm_model", false)
		AssertEqual(1, Rows.Length)
		AssertTrue(Rows[1] == C.Button)
		AssertEqual(2, C.Probe.Length)
		AssertEqual("health", C.Probe[1][1])
		AssertTrue(C.Probe[1][2], "a tray paint forces past the idle gate")
		AssertEqual("tags", C.Probe[2][1])
		AssertEqual(1, C.Probe[2].Length)
		AssertEqual("api", C.Captions[1][1])
		AssertEqual("Caption text", C.Captions[1][2])
		AssertEqual(1, C.Refreshed)
		AssertEqual("shown-model", C.Thought[1])
		Args := C.Command
		AssertEqual("llm_model_selector_commands", Args[1])
		AssertEqual(MenuCommand.LLM_MODEL_SELECTOR, Args[2])
		AssertEqual(0, C.Opened)
		Args[3][MenuCommand.LLM_MODEL_SELECTOR].Call("a", 1, 0)
		AssertEqual(1, C.Opened)
		AssertEqual("built", Args[4]["llm_model_selector_caption"].Call())
		AssertTrue(Args[4]["llm_model_selector_ready"].Call())

		_LLM_Menu := Map()
		C.Caption := ""
		Warnings := [Map("w", 1), Map("w", 2)]
		C.Thinking := true
		Rows := _LLM_Menu_EmitRow(Target, "llm_model", true, Warnings)
		AssertEqual("ollama", C.Captions[2][1], "the default backend")
		AssertEqual(t("menu.llm.no_model_none"), C.Captions[2][2])
		AssertFalse(C.Command[4]["llm_model_selector_ready"].Call(), "grayed while off")
		AssertEqual(5, Rows.Length)
		for Index, Expected in [Warnings[1], Warnings[2], C.Button, C.Info[1], C.Info[2]]
			AssertTrue(Rows[Index] == Expected, "row " . Index)

		C.Thinking := false
		AssertEqual(1, _LLM_Menu_EmitRow(Target, "llm_model", false, "not rows").Length)
		C.Thinking := true
		C.Info := false
		AssertThrows(() => _LLM_Menu_EmitRow(Target, "llm_model", false), "refused thinking information")
		C.Button := false
		AssertThrows(() => _LLM_Menu_EmitRow(Target, "llm_model", false), "refused button")
	}
}
Test("menu mutation: the model row carries the selector, warnings and thinking note", _MNU_EmitModelRow)

_MNU_ProfilePorts(S) {
	C := {Admission: [], Parent: 0, ParentArgs: 0, Children: [], Rows: ["parent"], RowsArgs: 0,
		RowsThrow: false, Pruned: [], Profiles: [], Frame: 0}
	S.Stub(MenuRenderer_TemplateRows, (Args*) => (C.Frame := Args, C.Admission))
	S.Stub(MenuRenderer_GroupRow, _Group)
	_Group(Args*) {
		C.ParentArgs := Args
		Args[3].Add("probe", (*) => 0)
		C.Children.Push(Args[3])
		if C.Parent == 0
			return Map("submenu", Args[3])
		return C.Parent
	}
	S.Stub(LLM_Menu_GetProfileLabel, (Id) => "label of " . Id)
	S.Stub(LLM_Menu_BuildProfileMenu, _Profile)
	_Profile() {
		M := Menu()
		M.Add("profile", (*) => 0)
		C.Profiles.Push(M)
		return M
	}
	S.Stub(_LLM_Menu_ProfileParentRows, (Args*) => (C.RowsArgs := Args, C.RowsThrow ? _MNU_Throw() : C.Rows))
	S.Stub(MenuDispatcher_PruneMenu, (M) => C.Pruned.Push(M))
	return C
}

_MNU_EmitProfileRow() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_ProfilePorts(S)
		_LLM_Menu := Map("profile_id", "p7")
		Target := Menu()
		Rows := _LLM_Menu_EmitRow(Target, "llm_profile", false)
		AssertTrue(Rows == C.Rows)
		AssertEqual("llm_profile_parent_frame_ahk", C.Frame[1])
		AssertEqual(0, C.Frame[4]["llm_profile_parent_rows"].Call().Length)
		AssertEqual("llm_profile_parent_ahk", C.ParentArgs[1])
		AssertEqual("llm_profile_parent", C.ParentArgs[2])
		AssertEqual("", C.ParentArgs[4]["llm_profile_parent_caption"].Call())
		AssertTrue(C.ParentArgs[4]["llm_profile_parent_ready"].Call())
		AssertEqual(0, _MNU_Count(C.Children[1]), "the admission probe child is deleted")
		AssertEqual(1, C.Pruned.Length)
		AssertTrue(C.Pruned[1] == C.Children[1])
		AssertTrue(C.RowsArgs[1] == C.Profiles[1])
		AssertEqual("label of p7", C.RowsArgs[2])
		AssertFalse(C.RowsArgs[3])
		AssertEqual(1, _MNU_Count(C.Profiles[1]), "the published child is kept")
		_LLM_Menu_EmitRow(Target, "llm_profile", true)
		AssertTrue(C.RowsArgs[3])
		AssertFalse(C.ParentArgs[4]["llm_profile_parent_ready"].Call())
	}
}
Test("menu mutation: the profile row admits its frames then publishes the child", _MNU_EmitProfileRow)

_MNU_EmitProfileRefusals() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_ProfilePorts(S)
		_LLM_Menu := Map("profile_id", "p")
		Target := Menu()
		Emit := () => _LLM_Menu_EmitRow(Target, "llm_profile", false)
		for Bad in [false, [1]] {
			C.Admission := Bad
			AssertThrows(Emit, "refused admission")
		}
		AssertEqual(0, C.Children.Length, "nothing is built past a refused admission")
		C.Admission := []
		for Bad in ["no", Map(), Map("submenu", Menu())] {
			C.Parent := Bad
			AssertThrows(Emit, "refused parent frame")
		}
		AssertEqual(0, C.Profiles.Length, "no profile child past a refused parent")
		C.Parent := 0
		for Bad in [false, [], [1, 2], "throw"] {
			C.RowsThrow := Bad is String
			C.Rows := Bad
			C.Pruned := []
			Thrown := 0
			try Emit.Call()
			catch as Err
				Thrown := Err
			AssertTrue(Thrown is Error, "withdrawn parent rows")
			Child := C.Profiles[C.Profiles.Length]
			AssertEqual(0, _MNU_Count(Child), "the refused profile child is deleted")
			AssertTrue(C.Pruned[C.Pruned.Length] == Child, "and pruned")
			if C.RowsThrow
				AssertEqual("injected failure", Thrown.Message, "the cause is kept")
		}
	}
}
Test("menu mutation: a refused profile frame throws and leaves no child", _MNU_EmitProfileRefusals)

_MNU_EmitUnknownAndCaptured() {
	_MNU_Run(Body)
	Body(S) {
		Target := Menu(), Other := Menu()
		Rows := _LLM_Menu_EmitRow(Target, "llm_future", false)
		AssertTrue(Rows is Array && Rows.Length == 0)
		Warnings := S.Level("warn")
		AssertEqual(1, Warnings.Length)
		AssertEqual("llm_future", Warnings[1][4])
		AssertThrows(() => _LLM_Menu_EmitRow(Map(), "llm_future", false), "a row needs a native menu")

		S.Stub(_LLM_Menu_EmitRow, (Args*) => (S.Calls.Push(["emit", Args*]), "emitted"))
		S.Stub(_LLM_Menu_GreyConfigParents, (Args*) => (S.Calls.Push(["grey", Args*]), "greyed"))
		AssertEqual("greyed", _LLM_Menu_EmitCapturedRow(Target, "id", true, "warn", Target, "LLM"))
		AssertEqual("emit,grey", S.Names())
		Emit := S.Calls[1], Grey := S.Calls[2]
		AssertTrue(Emit[2] == Target && Emit[3] == "id" && Emit[4] && Emit[5] == "warn")
		AssertTrue(Grey[2] == "id" && Grey[3] == "emitted" && Grey[4])
		for Pair in [[Map(), Target], [Target, Map()], [Target, Other]]
			AssertThrows(_LLM_Menu_EmitCapturedRow.Bind(Pair[1], "id", false, [], Pair[2], "LLM"),
				"a row cannot leave its detached menu")
		AssertEqual("emit,grey", S.Names(), "a refused capture emits nothing")
	}
}
Test("menu mutation: unknown rows are skipped and captured rows stay on their child", _MNU_EmitUnknownAndCaptured)





; ===================================
; ===================================
; ======= 4/ Layout cache ===========
; ===================================
; ===================================

; The layout caches for the whole process, so each manifest answer is read by
; the production module, loaded into a fresh child process. The folder is never
; one a stopped run left, and a child that raises ends instead of showing a window.
_MNU_LayoutChild(Mode) {
	Dir := A_Temp . "\ergopti_menu_layout_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
		. "_" . Random(1000, 999999) . "_" . Mode
	Script := Dir . "\child.ahk", Receipt := Dir . "\receipt.txt"
	Harness := '
(
#Requires AutoHotkey v2.0
#NoTrayIcon
; The module names collaborators this child never calls.
#Warn All, Off
OnError((*) => ExitApp(9))
global Reads := 0, Warnings := 0
LoggerWarn(Args*) {
	global Warnings
	Warnings += 1
}
_MR_IsForAhk(Entry) => Entry.Get("ahk", true)
_MR_Get(Obj, Key, Default := "") => Obj.Has(Key) ? Obj[Key] : Default
_MR_GetMenuDef(Key) {
	global Reads
	Reads += 1
	if Key != "llm_menu" || A_Args[1] == "throws"
		throw Error("no manifest")
	if A_Args[1] == "empty"
		return ["separator", Map("id", "command"), Map("id", "linux", "disabled_when_off", true, "ahk", false)]
	return ["separator", Map("id", "command"), Map("id", "linux", "disabled_when_off", true, "ahk", false),
		Map("id", "b", "disabled_when_off", false), Map("id", "a", "disabled_when_off", true)]
}
First := _LLM_MenuLayout_Rows()
Second := _LLM_MenuLayout_Rows()
Out := ""
for Row in First
	Out .= Row["id"] "=" Row["disabled_when_off"] ";"
FileAppend(Out "|" Reads "|" Warnings "|" (First == Second), A_Args[2], "UTF-8")
)'
	DirCreate(Dir)
	try {
		Include := "#Include " . _DriverProductionFileForSymbol("LLM_Menu_BuildSubmenu")
		FileAppend(Harness . "`n" . Include . "`n", Script, "UTF-8")
		Exit := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" ' . Mode . ' "' . Receipt . '"', Dir)
		AssertEqual(0, Exit, "the child ran")
		return FileRead(Receipt, "UTF-8")
	} finally DirDelete(Dir, true)
}

_MNU_LayoutCache() {
	Fallback := "llm_model=1;llm_profile=1;llm_trigger=1;llm_generation_settings=1;llm_display=1;"
		. "llm_navigation=1;llm_ollama_runtime=1;"
	AssertEqual("b=0;a=1;|1|0|1", _MNU_LayoutChild("manifest"),
		"only this platform's settings rows, in manifest order, read once")
	AssertEqual(Fallback . "|1|1|1", _MNU_LayoutChild("empty"), "no row for Windows: fallback and one warning")
	AssertEqual(Fallback . "|1|1|1", _MNU_LayoutChild("throws"), "an unreadable manifest: fallback and one warning")
}
Test("menu mutation: the layout filters the manifest and falls back when it cannot", _MNU_LayoutCache)
