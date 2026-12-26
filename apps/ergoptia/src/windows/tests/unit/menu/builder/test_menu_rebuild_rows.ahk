; tests/unit/menu/builder/test_menu_rebuild_rows.ahk

; ==============================================================================
; MODULE: Tray Staging, Publication and Rebuild Entry Points
; DESCRIPTION:
; The root staging operations, publication, boot projection decisions and public
; rebuild entries of menu/ui/builder/rebuild.ahk that the coordinator tests do
; not reach.
;
; FEATURES & RATIONALE:
; 1. The test process has its own tray: publication is read back from it and
;    cleared afterwards.
; 2. Root coordinator globals are saved and restored around each case.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Runs Body with an idle, never-published root coordinator and no staging.
_TMRB_Idle(Body) {
	global _TrayMenuStage, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration, _TrayRootActive
	global _TrayRootBootDetailsPending, _TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn
	global _TrayRootLatestCallerLlm, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount
	Saved := [_TrayMenuStage, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration, _TrayRootActive,
		_TrayRootBootDetailsPending, _TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn,
		_TrayRootLatestCallerLlm, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount]
	try {
		_TrayMenuStage := false, _TrayRootActive := false, _TrayRootBootDetailsPending := false
		_TrayRootRequestedGeneration := 0, _TrayRootPublishedGeneration := 0
		Body.Call()
	} finally {
		_TrayMenuStage := Saved[1], _TrayRootRequestedGeneration := Saved[2]
		_TrayRootPublishedGeneration := Saved[3], _TrayRootActive := Saved[4]
		_TrayRootBootDetailsPending := Saved[5], _TrayRootLatestAuthorizeFn := Saved[6]
		_TrayRootLatestWorkerFn := Saved[7], _TrayRootLatestCallerLlm := Saved[8]
		_TrayRootRetryGeneration := Saved[9], _TrayRootAutomaticRetryCount := Saved[10]
	}
}

_TMRB_State(Position) {
	return DllCall("GetMenuState", "ptr", A_TrayMenu.Handle, "uint", Position, "uint", 0x400, "uint")
}

_TMRB_Stage() {
	Child := Menu()
	Child.Add("inner", (*) => 0)
	TrayMenuStage_Add("tmrb parent", Child)
	TrayMenuStage_Add()
	TrayMenuStage_AddAction("tmrb action", (*) => 0)
	TrayMenuStage_Check("tmrb parent")
	TrayMenuStage_Disable("tmrb action")
}

_TMRB_AssertDrawn() {
	AssertEqual(3, TrayMenuItemCount(A_TrayMenu))
	AssertEqual("tmrb parent", _CTC_LabelAt(A_TrayMenu, 0))
	Assert(DllCall("GetSubMenu", "ptr", A_TrayMenu.Handle, "int", 0, "ptr") != 0, "the parent opens its submenu")
	Assert(_TMRB_State(1) & 0x800, "the separator sits between")
	AssertEqual("tmrb action", _CTC_LabelAt(A_TrayMenu, 2))
	Assert(_CTC_IsChecked(A_TrayMenu, 0), "the parent is ticked")
	Assert(_TMRB_State(2) & 0x3, "the action is greyed")
	Id := DllCall("GetMenuItemID", "ptr", A_TrayMenu.Handle, "int", 2, "uint")
	global _MenuDispatchCallbacks
	Assert(_MenuDispatchCallbacks.Has(Id), "the action is registered with the dispatcher")
}





; ======================================
; ======================================
; ======= 2/ Staging and publish =======
; ======================================
; ======================================

_TMRB_Publication() {
	global _TrayMenuStage
	A_TrayMenu.Delete()
	try {
		AssertEqual(-1, TrayMenuStage_Length(), "outside staging there is nothing to count")
		AssertThrows(() => TrayMenuStage_Publish(), "publication needs a stage")
		Records := TrayMenuStage_Begin()
		AssertThrows(TrayMenuStage_Begin, "one staging at a time")
		_TMRB_Stage()
		AssertEqual(5, TrayMenuStage_Length())
		AssertEqual(0, TrayMenuItemCount(A_TrayMenu), "staging draws nothing")
		AssertEqual(false, TrayMenuStage_Publish(() => 0), "a refused ticket publishes nothing")
		AssertFalse(IsObject(_TrayMenuStage))
		AssertEqual(0, TrayMenuItemCount(A_TrayMenu))
		TrayMenuStage_Begin()
		_TMRB_Stage()
		AssertEqual(true, TrayMenuStage_Publish(() => 1))
		AssertFalse(IsObject(_TrayMenuStage))
		_TMRB_AssertDrawn()
		TrayMenuStage_Begin()
		Seen := 0
		Apply(Staged) {
			Seen := Staged.Length
			return 1
		}
		TrayMenuStage_Add("x")
		AssertEqual(true, TrayMenuStage_Publish(0, Apply), "an adapter publishes in place of the tray")
		AssertEqual(1, Seen)
		AssertEqual(3, TrayMenuItemCount(A_TrayMenu))
		TrayMenuStage_Begin()
		AssertThrows(() => TrayMenuStage_Publish(0, (*) => 0), "a refusing adapter is a failure")
		AssertFalse(IsObject(_TrayMenuStage), "and releases the stage")
		TrayMenuStage_Begin()
		TrayMenuStage_Abort()
		AssertFalse(IsObject(_TrayMenuStage))
	} finally A_TrayMenu.Delete()
}
Test("tray staging: rows are drawn only at an authorized publication", _TMRB_Idle.Bind(_TMRB_Publication))

; Outside staging the same calls act on the tray at once.
_TMRB_Live() {
	A_TrayMenu.Delete()
	try {
		_TMRB_Stage()
		_TMRB_AssertDrawn()
	} finally A_TrayMenu.Delete()
}
Test("tray staging: outside a stage the rows change the tray at once", _TMRB_Idle.Bind(_TMRB_Live))





; ======================================
; ======================================
; ======= 3/ Boot projections ==========
; ======================================
; ======================================

_TMRB_Projections() {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := IsSet(_LLM_Menu) ? _LLM_Menu : unset
	SavedHandle := IsSet(_LLM_Menu_Handle) ? _LLM_Menu_Handle : unset
	try {
		for Spec in [[0, false], [Map(), false], [Map("enabled", true), false],
				[Map("enabled", true, "backend", "ollama"), false], [Map("enabled", false, "backend", "api"), false],
				[Map("enabled", true, "backend", "api"), true]] {
			_LLM_Menu := Spec[1]
			AssertEqual(Spec[2] ? true : false, _TrayRootApiBootProjectionNeeded() ? true : false, "spec " . A_Index)
		}
		_LLM_Menu_Handle := 0
		AssertTrue(_TrayRootBootIaPopulationNeeded(), "no AI menu yet")
		Empty := Menu()
		_LLM_Menu_Handle := Empty
		AssertTrue(_TrayRootBootIaPopulationNeeded(), "an empty one needs filling")
		Empty.Add("row", (*) => 0)
		AssertFalse(_TrayRootBootIaPopulationNeeded(), "a filled one does not")
		_LLM_Menu_Handle := {}
		AssertTrue(_TrayRootBootIaPopulationNeeded(), "an unreadable handle is recovered")
	} finally {
		_LLM_Menu := IsSet(SavedMenu) ? SavedMenu : unset
		_LLM_Menu_Handle := IsSet(SavedHandle) ? SavedHandle : unset
	}
	Armed := []
	Request() => 0
	Schedule(Fn, Delay) => Armed.Push(Delay)
	AssertFalse(_TrayRootScheduleBootProjectionIfDisabled(true, Request, Schedule, 5))
	AssertEqual(0, Armed.Length)
	AssertTrue(_TrayRootScheduleBootProjectionIfDisabled(false, Request, Schedule, 5))
	AssertEqual(-5, Armed[1], "armed once, after the delay")
	for Bad in [[0, Schedule, 5], [Request, 0, 5], [Request, Schedule, 0], [Request, Schedule, "5"]]
		AssertThrows(_TrayRootScheduleBootProjectionIfDisabled.Bind(false, Bad[1], Bad[2], Bad[3]))
}
Test("tray root: the boot arms the AI projection only when nothing else will", _TMRB_Projections)





; ==========================================
; ==========================================
; ======= 4/ Rebuild entry points ==========
; ==========================================
; ==========================================

_TMRB_Rebuild() {
	global _TrayRootActive, _TrayRootPublishedGeneration, _TrayMenuFont
	Calls := []
	Worker(Authorize) {
		Calls.Push(Authorize.Call())
		return 1
	}
	_TrayRootActive := true
	AssertEqual("queued", RebuildTrayMenu(0, Worker, "queued"), "a busy owner queues the request")
	AssertEqual(0, Calls.Length)
	_TrayRootActive := false
	SavedFont := _TrayMenuFont
	Requests := _PerfCountersOwner().Counts.Get("menu.rebuild_request", 0)
	Font := {TrayHandles: Map(1, 1), FontKey: "stale", MenuTokens: Map(), Items: Map(), MenuFaces: Map(), Theme: 0}
	try {
		_TrayMenuFont := Font
		Seen := _TMCR_Observe(() => RebuildTrayMenu(0, Worker))
		AssertEqual(1, Calls.Length)
		AssertTrue(Calls[1], "the worker holds a live ticket")
		AssertContains(Seen.log, "Menu tree rebuilt in")
		AssertEqual("", Font.FontKey, "the reading font follows the new root")
		AssertEqual(Requests + 1, _PerfCountersOwner().Counts.Get("menu.rebuild_request", 0),
			"each request is counted")
		Font.FontKey := "stale"
		AssertEqual(false, RebuildTrayMenu(0, (*) => 0), "a refused publication")
		AssertEqual("stale", Font.FontKey, "leaves the font alone")
	} finally {
		_TrayMenuFont := SavedFont
		if !IsObject(SavedFont)
			OnMessage(TRAY_MENU_FONT_WM_INITMENUPOPUP, TrayMenuFont_OnInitPopup, 0)
	}
}
Test("tray root: a rebuild queues behind a running one, else publishes and reports",
	_TMRB_Idle.Bind(_TMRB_Rebuild))

_TMRB_PauseState() {
	global _TrayRootPublishedGeneration, _TrayRootRequestedGeneration, _TrayRootActive, _TrayRootBootDetailsPending
	AssertFalse(TrayMenu_RebuildForPauseState(), "no root yet: the boot reads the pause itself")
	_TrayRootActive := true
	_TrayRootRequestedGeneration := 1, _TrayRootPublishedGeneration := 1
	AssertTrue(TrayMenu_RebuildForPauseState(), "a published root is rebuilt")
	AssertEqual(2, _TrayRootRequestedGeneration)
	_TrayRootBootDetailsPending := true
	AssertFalse(TrayMenu_RebuildForPauseState(), "boot details still pending: their build reads the pause")
	AssertEqual(2, _TrayRootRequestedGeneration)
}
Test("tray root: a pause rebuilds only a published root", _TMRB_Idle.Bind(_TMRB_PauseState))

_TMRB_Tickets() {
	global _TrayRootRequestedGeneration, _TrayRootLifecycleEpoch
	Epoch := _TrayRootLifecycleEpoch
	_TrayRootRequestedGeneration := 3
	AssertTrue(_TrayRootPublishAuthorized(3, Epoch))
	AssertFalse(_TrayRootPublishAuthorized(2, Epoch), "a newer request retires the ticket")
	AssertFalse(_TrayRootPublishAuthorized(3, Epoch - 1), "a pause retires the ticket")
	Throwing() {
		throw Error("no")
	}
	AssertFalse(_TrayRootPublishAuthorized(3, Epoch, Throwing))
	AssertFalse(_TrayRootPublishAuthorized(3, Epoch, () => "1"), "only a plain true authorizes")
	AssertFalse(_TrayRootPublishAuthorized(3, Epoch, () => 2))
	AssertTrue(_TrayRootPublishAuthorized(3, Epoch, () => 1))
	AssertTrue(_TrayRootServiceRetainedWork(), "nothing to serve")
	AssertTrue(_TrayRootServiceRetainedWork(Throwing), "an ordinary failure does not stop the watchdog")
	Fatal() {
		throw TrayRootFatalContextError("fatal")
	}
	AssertFalse(_TrayRootServiceRetainedWork(Fatal))
}
Test("tray root: a ticket is valid only for the latest request of its pause epoch",
	_TMRB_Idle.Bind(_TMRB_Tickets))

_TMRB_LogLevel() {
	global LOGGER_MIN_LEVEL, ConfigurationFile
	SavedLevel := LOGGER_MIN_LEVEL, SavedPath := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Fixture := _ScopeOwnerFixture()
	Rebuilds := []
	Answer := ""
	try {
		ConfigurationFile := Fixture.path
		Seen := _TMCR_Observe(() => Answer := LoggerSetLevel("LOUD", , , () => Rebuilds.Push(1)))
		AssertEqual(false, Answer)
		AssertContains(Seen.log, "unknown level 'LOUD'")
		Seen := _TMCR_Observe(() => Answer := LoggerSetLevel("DEBUG", , , () => Rebuilds.Push(1)))
		AssertEqual(true, Answer)
		AssertContains(Seen.log, "Log level set to DEBUG.")
		AssertEqual(1, Rebuilds.Length, "the menu is redrawn once")
		AssertEqual("DEBUG", TOML_ParseFreshFile(Fixture.path)["script"][ConfigLeaf.LOG_LEVEL])
	} finally {
		ConfigurationFile := IsSet(SavedPath) ? SavedPath : unset
		LOGGER_MIN_LEVEL := SavedLevel
		_LoggerRefreshFastFlags()
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("tray log level: an unknown level is refused, a known one stored and announced", _TMRB_LogLevel)

_TMRB_HotstringsInvariant() {
	global _HSLR_Active, _HSLR_RequestedGeneration, _HSLR_PublishedGeneration, HSE_RebuildInProgress
	Saved := [_HSLR_Active, _HSLR_RequestedGeneration, _HSLR_PublishedGeneration, HSE_RebuildInProgress]
	try {
		_HSLR_Active := true, HSE_RebuildInProgress := true
		_HSLR_RequestedGeneration := 4, _HSLR_PublishedGeneration := 4
		Said := ""
		try _HSLR_DrainOwner((*) => 1)
		catch as Err
			Said := Err.Message
		AssertEqual("Live-rebuild owner has no pending generation", Said)
		AssertFalse(_HSLR_Active, "the owner is released")
		AssertFalse(HSE_RebuildInProgress, "and the matcher fence lowered")
	} finally {
		_HSLR_Active := Saved[1], _HSLR_RequestedGeneration := Saved[2]
		_HSLR_PublishedGeneration := Saved[3], HSE_RebuildInProgress := Saved[4]
	}
}
Test("tray hotstring rebuild: an owner with nothing pending releases and fails", _TMRB_HotstringsInvariant)
