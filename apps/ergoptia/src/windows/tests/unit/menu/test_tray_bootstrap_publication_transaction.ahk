; tests/unit/menu/test_tray_bootstrap_publication_transaction.ahk

; ==============================================================================
; MODULE: Cold Tray Bootstrap Behavior
; DESCRIPTION:
; AHK-009 behavioral regression. The bootstrap helper must publish exactly one
; inert status row through the injected menu port, never depend on a live tray
; during tests, and surface invalid input before any partial publication.
; ==============================================================================

#Requires AutoHotkey v2.0

/** A later menu repaint cannot withdraw completed input initialization. */
_TBPT_CommandReadyRepaint(Id) {
	State := Map("ready", true, "commands", [], "timers", [])
	Panel := TrayStartupCommands(() => State["ready"],
		(Command) => State["commands"].Push(Command), (Fn, Delay) => State["timers"].Push(Fn))
	AssertTrue(Panel.Request(Id))
	AssertEqual(1, State["timers"].Length)
	State["ready"] := false
	State["timers"][1].Call()
	AssertEqual(1, State["commands"].Length, "An admitted lifecycle command survives temporary menu unreadiness.")
	AssertEqual(Id, State["commands"][1])
	AssertEqual("", Panel.Pending)
	State["timers"][1].Call()
	AssertEqual(1, State["commands"].Length, "A retained command is delivered exactly once.")
	Panel.Retire()
	AssertFalse(Panel.Request(Id))
	State["timers"][1].Call()
	AssertEqual(1, State["commands"].Length, "Retired ownership cannot deliver another command.")
}
for _TBPT_Command in ["quit", "suspend", "reload"]
	Test("startup lifecycle command survives menu repaint: " . _TBPT_Command . " (startup-command-ready-repaint)",
		_TBPT_CommandReadyRepaint.Bind(_TBPT_Command))

/** Diagnostic logging and scheduling consume the same observed readiness. */
_TBPT_CommandSingleReadyRead() {
	Reads := 0, Commands := [], Timers := []
	Panel := TrayStartupCommands(ReadReady, (Command) => Commands.Push(Command), (Fn, Delay) => Timers.Push(Fn))
	AssertTrue(Panel.Request("quit"))
	AssertEqual(1, Timers.Length, "The accepted readiness cannot be lost to a second reader call.")
	AssertEqual(1, Reads)
	Timers[1].Call()
	AssertEqual(1, Commands.Length)
	AssertEqual("quit", Commands[1])
	AssertEqual(1, Reads, "Completed initialization does not need to be reacquired before delivery.")
	Panel.Retire()
	ReadReady() {
		Reads += 1
		return Reads == 1
	}
}
Test("startup lifecycle command reads readiness once (startup-command-ready-repaint)", _TBPT_CommandSingleReadyRead)

/** A cold request acquires completed initialization through its notification owner. */
_TBPT_CommandNotifiedReadyRepaint() {
	State := Map("ready", false, "commands", [], "timers", [])
	Panel := TrayStartupCommands(() => State["ready"],
		(Command) => State["commands"].Push(Command), (Fn, Delay) => State["timers"].Push(Fn))
	AssertTrue(Panel.Request("quit"))
	AssertEqual(0, State["timers"].Length, "Cold input owners cannot deliver Quit.")
	AssertFalse(Panel.NotifyReady())
	State["ready"] := true
	AssertTrue(Panel.NotifyReady())
	AssertEqual(1, State["timers"].Length)
	State["ready"] := false
	State["timers"][1].Call()
	AssertEqual(1, State["commands"].Length, "Notified readiness survives menu repaint.")
	AssertEqual("quit", State["commands"][1])
	State["timers"][1].Call()
	AssertEqual(1, State["commands"].Length)
	Panel.Retire()
}
Test("cold startup lifecycle notification survives menu repaint (startup-command-ready-repaint)",
	_TBPT_CommandNotifiedReadyRepaint)

class _TBPT_FakeMenu {
	__New() {
		this.Items := Map()
		this.Calls := []
		this.DeleteCalls := 0
		this.AddCalls := 0
		this.DisableCalls := 0
	}

	Delete() {
		this.DeleteCalls += 1
		this.Calls.Push("delete")
		this.Items.Clear()
	}

	Add(Label, Callback) {
		this.AddCalls += 1
		this.Calls.Push("add")
		this.Items[Label] := Map("callback", Callback, "enabled", true)
	}

	Disable(Label) {
		this.DisableCalls += 1
		this.Calls.Push("disable")
		if !this.Items.Has(Label)
			throw Error("cannot disable an absent item")
		this.Items[Label]["enabled"] := false
	}

	ApplyStage(Stage) {
		this.Calls.Push("publish")
		this.Items.Clear()
		for _, Entry in Stage {
			if (Entry["kind"] == "submenu" || Entry["kind"] == "action")
				this.Items[Entry["label"]] := Map("enabled", true)
			else if (Entry["kind"] == "disable"
				&& this.Items.Has(Entry["label"]))
				this.Items[Entry["label"]]["enabled"] := false
		}
		return true
	}
}

_TBPT_InstallsOneDisabledStatus() {
	MenuPort := _TBPT_FakeMenu()
	AssertTrue(_InstallSafeBootstrapTray("Starting…", MenuPort))
	AssertEqual(1, MenuPort.DeleteCalls,
		"the helper must own replacement of the old root, not rely on a caller-side Delete")
	AssertEqual(1, MenuPort.AddCalls,
		"the bootstrap must publish exactly one row")
	AssertEqual(1, MenuPort.DisableCalls,
		"the published status must be made inert")
	AssertEqual(1, MenuPort.Items.Count)
	AssertTrue(MenuPort.Items.Has("Starting…"))
	Item := MenuPort.Items["Starting…"]
	AssertFalse(Item["enabled"])
	AssertTrue(HasMethod(Item["callback"], "Call"))
	AssertEqual(0, Item["callback"].Call())
	AssertEqual(3, MenuPort.Calls.Length)
	AssertEqual("delete", MenuPort.Calls[1])
	AssertEqual("add", MenuPort.Calls[2])
	AssertEqual("disable", MenuPort.Calls[3],
		"the old root must be retired only inside the bootstrap publication transaction")
}

_TBPT_InvalidLabelCannotPartiallyPublish() {
	MenuPort := _TBPT_FakeMenu()
	ThrewValueError := false
	try _InstallSafeBootstrapTray("", MenuPort)
	catch as Err
		ThrewValueError := Err is ValueError
	AssertTrue(ThrewValueError,
		"an invalid bootstrap label must fail at the admission boundary")
	AssertEqual(0, MenuPort.DeleteCalls)
	AssertEqual(0, MenuPort.AddCalls)
	AssertEqual(0, MenuPort.DisableCalls)
	AssertEqual(0, MenuPort.Items.Count)
}

_TBPT_DefaultLabelTruthfullySignalsStartup() {
	MenuPort := _TBPT_FakeMenu()
	AssertTrue(_InstallSafeBootstrapTray(, MenuPort))
	AssertEqual(1, MenuPort.Items.Count)
	AssertTrue(MenuPort.Items.Has("Ergoptia — Starting…"),
		"the pre-i18n bootstrap must describe startup, not expose an unexplained brand-only row")
	AssertFalse(MenuPort.Items["Ergoptia — Starting…"]["enabled"])
}

_TBPT_BuildFailureRetainsBootstrapUntilCompletePublish() {
	global _TrayMenuStage
	SavedStage := _TrayMenuStage
	MenuPort := _TBPT_FakeMenu()
	try {
		_TrayMenuStage := false
		_InstallSafeBootstrapTray("Starting…", MenuPort)
		AssertEqual(1, MenuPort.Items.Count)

		; Detached work may fail or be cancelled before publication. The live root
		; must remain the bootstrap because staging never mutates MenuPort.
		TrayMenuStage_Begin()
		TrayMenuStage_Add("AI", 0)
		TrayMenuStage_Abort()
		AssertEqual(1, MenuPort.Items.Count)
		AssertTrue(MenuPort.Items.Has("Starting…"),
			"a failed detached build must retain the complete bootstrap root")

		TrayMenuStage_Begin()
		TrayMenuStage_Add("Global", 0)
		TrayMenuStage_Add("AI", 0)
		TrayMenuStage_Add("Quit", 0)
		AssertTrue(TrayMenuStage_Publish(0,
			ObjBindMethod(MenuPort, "ApplyStage")))
		AssertEqual(3, MenuPort.Items.Count,
			"the bootstrap may retire only when one complete staged root is ready")
		AssertFalse(MenuPort.Items.Has("Starting…"))
		AssertTrue(MenuPort.Items.Has("Global"))
		AssertTrue(MenuPort.Items.Has("AI"))
		AssertTrue(MenuPort.Items.Has("Quit"))
	} finally {
		_TrayMenuStage := SavedStage
	}
}

Test("tray bootstrap: helper publishes one disabled status (ahk-009-tray-bootstrap-publication)",
	_TBPT_InstallsOneDisabledStatus)

_TBPT_EarlyClickCannotEnterNativeMenuLoop() {
	State := Map("ready", false, "shown", 0, "scheduled", [])
	Gate := TrayStartupClick(() => State["ready"],
		() => State["shown"] += 1,
		(Fn, Delay) => State["scheduled"].Push([Fn, Delay]), (*) => 0)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x205, 0x404, 0),
		"an early context request must be consumed before the native menu freezes bootstrap")
	AssertEqual(0, Gate.OnTrayMessage(0, 0x7B, 0x404, 0))
	AssertTrue(Gate.Pending)
	AssertEqual(2, Gate.RequestCount)
	AssertEqual(0, State["shown"])
	AssertEqual(0, State["scheduled"].Length)
	AssertEqual("", Gate.OnTrayMessage(0, 0x405, 0x404, 0),
		"updater balloon notifications must remain owned by the updater")
	Threw := false
	try Gate.NotifyReady()
	catch
		Threw := true
	AssertTrue(Threw, "a queued menu may not open before its root publishes")
	State["ready"] := true
	AssertTrue(Gate.NotifyReady())
	AssertFalse(Gate.Pending)
	AssertFalse(Gate.NotifyReady(), "multiple early clicks must open one menu")
	AssertEqual(1, State["scheduled"].Length)
	AssertEqual(-1, State["scheduled"][1][2])
	AssertEqual("", Gate.OnTrayMessage(0, 0x205, 0x404, 0),
		"ready clicks must use the ordinary native dispatcher")
	State["scheduled"][1][1].Call()
	AssertEqual(1, State["shown"])
}

Test("tray bootstrap: early clicks wait without blocking startup (tray-click-2026-10-02)",
	_TBPT_EarlyClickCannotEnterNativeMenuLoop)

_TBPT_NativeCommandsRetainOneIntent() {
	State := Map("ready", false, "commands", [], "timers", [])
	Panel := TrayStartupCommands(() => State["ready"],
		(Id) => State["commands"].Push(Id),
		(Fn, Delay) => State["timers"].Push(Fn))
	AssertTrue(Panel.Request("suspend"))
	AssertFalse(Panel.Request("reload"), "one click owns one retained intent")
	AssertFalse(Panel.Dispatch(), "a native startup callback cannot enter partial lifecycle state")
	AssertEqual(0, State["timers"].Length)
	State["ready"] := true
	AssertTrue(Panel.NotifyReady())
	AssertTrue(Panel.NotifyReady())
	for Fn in State["timers"]
		Fn.Call()
	AssertEqual(1, State["commands"].Length, "repeated readiness cannot execute twice")
	AssertEqual("suspend", State["commands"][1])
	AssertTrue(Panel.Request("quit"))
	Panel.Retire()
	AssertFalse(Panel.Dispatch(), "retired startup surfaces reject outstanding callbacks")
	AssertFalse(Panel.Request("reload"))
	AssertEqual(1, State["commands"].Length)
}

_TBPT_EarlyNativeClickUsesTheActualRoot() {
	State := Map("ready", false, "popup", 0, "native", 0, "closed", 0, "timers", [])
	Gate := TrayStartupClick(() => State["ready"],
		() => State["native"] += 1,
		(Fn, Delay) => State["timers"].Push(Fn), (*) => 0,
		() => State["popup"] += 1, () => State["closed"] += 1, 0, () => true)
	AssertEqual("", Gate.OnTrayMessage(0, 0x205, 0x404, 0),
		"an early click must reach AHK's real native tray immediately")
	AssertEqual(0, State["popup"], "no temporary loading UI may replace the native menu")
	AssertFalse(Gate.Pending, "native navigation must not reopen a second menu later")
	AssertEqual(0, State["timers"].Length)
	State["ready"] := true
	AssertFalse(Gate.NotifyReady())
	AssertEqual(0, State["native"])
}

_TBPT_RepeatedEarlyClickWaitsForCompleteRoot() {
	State := Map("ready", false, "popup", 0, "native", 0, "timers", [])
	Gate := TrayStartupClick(() => State["ready"],
		() => State["native"] += 1,
		(Fn, Delay) => State["timers"].Push(Fn), (*) => 0,
		() => State["popup"] += 1, 0, 0, () => true)
	AssertEqual("", Gate.OnTrayMessage(0, 0x205, 0x404, 0))
	Gate.OnNativeMenuLoop(0, 0, 0x211, 0)
	Gate.OnNativeMenuLoop(0, 0, 0x212, 0)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x205, 0x404, 0),
		"the next early click must not enter another loop that suspends initialization")
	AssertEqual(0, Gate.OnTrayMessage(0, 0x7B, 0x404, 0))
	AssertTrue(Gate.Pending)
	AssertEqual(0, State["popup"], "retaining a repeat never constructs a loading UI")
	AssertEqual(0, State["timers"].Length, "full publication owns the release")
	State["ready"] := true
	AssertTrue(Gate.NotifyReady())
	AssertFalse(Gate.NotifyReady())
	AssertEqual(1, State["timers"].Length, "repeat requests coalesce into one full-menu opening")
	State["timers"][1].Call()
	AssertEqual(1, State["native"])
	AssertEqual("", Gate.OnTrayMessage(0, 0x205, 0x404, 0),
		"ready clicks retain normal native behavior")
}

Test("tray bootstrap: repeated early clicks wait for the complete root (tray-native-repeat-2026-10-02)",
	_TBPT_RepeatedEarlyClickWaitsForCompleteRoot)

Test("tray bootstrap: native commands retain exactly one intent (tray-native-2026-10-02)",
	_TBPT_NativeCommandsRetainOneIntent)

_TBPT_AcceptedNativeCommandSurvivesReplacement() {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences
	SavedEpoch := _MenuDispatcherEpoch
	SavedSequences := _MenuDispatchClickSequences
	State := Map("busy", true, "commands", [], "timers", [])
	Owner := TrayStartupCommands(() => true, (Id) => State["commands"].Push(Id),
		(Fn, Delay) => State["timers"].Push(Fn))
	try {
		MenuCommandRun(ObjBindMethod(Owner, "Request", "reload"), [], 0,
			() => State["busy"], (Fn, Delay) => State["timers"].Push(Fn))
		AssertEqual(1, State["timers"].Length)
		MenuDispatcher_BeginReplacement()
		State["busy"] := false
		State["timers"][1].Call()
		AssertEqual(2, State["timers"].Length,
			"an already accepted command remains admitted after full-root publication")
		State["timers"][2].Call()
		State["timers"][2].Call()
		AssertEqual(1, State["commands"].Length)
		AssertEqual("reload", State["commands"][1])
	} finally {
		_MenuDispatcherEpoch := SavedEpoch
		_MenuDispatchClickSequences := SavedSequences
	}
}
Test("tray bootstrap: accepted commands survive dispatcher replacement (tray-native-2026-10-02)",
	_TBPT_AcceptedNativeCommandSurvivesReplacement)

_TBPT_CancelInvalidatesScheduledMenu() {
	State := Map("ready", false, "native", 0, "timers", [])
	Gate := TrayStartupClick(() => State["ready"], () => State["native"] += 1,
		(Fn, Delay) => State["timers"].Push(Fn), (*) => 0)
	Gate.OnTrayMessage(0, 0x205, 0x404, 0)
	State["ready"] := true
	AssertTrue(Gate.NotifyReady())
	AssertEqual(1, State["timers"].Length)
	Gate.CancelPending()
	State["timers"][1].Call()
	AssertEqual(0, State["native"], "Escape or a command cancels even an already scheduled native menu")
}

_TBPT_RegisterNativeFake(MenuObj, Label, Callback) {
	MenuObj.Add(Label, Callback)
	return 1
}

_TBPT_NativeRootHasNoLoadingStep() {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences, _I18nLocale
	SavedEpoch := _MenuDispatcherEpoch
	SavedSequences := _MenuDispatchClickSequences
	MenuPort := _TBPT_FakeMenu()
	Commands := []
	; The startup tray is labelled from the compiled startup projection, not from
	; the live t() cache an earlier i18n test may have replaced: compare with
	; the same authority so this test does not depend on test order.
	Labels := Map()
	for Row in SharedStartupTrayProjection(_I18nLocale)["commands"]
		Labels[Row["command"]] := Row["label"]
	try {
		AssertTrue(_InstallNativeStartupTray((Id, *) => Commands.Push(Id), MenuPort, _TBPT_RegisterNativeFake))
		AssertEqual(3, MenuPort.Items.Count, "only genuine native commands are published")
		AssertEqual(0, MenuPort.DisableCalls)
		AssertFalse(MenuPort.Items.Has(t("common.loading")))
		AssertFalse(MenuPort.Items.Has(t("menu.global.starting")))
		for Id in ["suspend", "reload", "quit"] {
			Item := MenuPort.Items[Labels[Id]]
			AssertTrue(Item["enabled"])
			Item["callback"].Call()
			AssertEqual(Id, Commands[Commands.Length])
		}
	} finally {
		_MenuDispatcherEpoch := SavedEpoch
		_MenuDispatchClickSequences := SavedSequences
	}
}

_TBPT_OnboardingOwnsEarlyClick() {
	State := Map("popup", 0)
	Gate := TrayStartupClick(() => false, (*) => 0, (*) => 0, (*) => 0,
		() => State["popup"] += 1, 0, () => true)
	AssertEqual(0, Gate.OnTrayMessage(0, 0x205, 0x404, 0))
	AssertFalse(Gate.Pending, "a first-run process never releases lifecycle intents")
	AssertEqual(0, State["popup"], "the wizard remains the only first-run command owner")
}

Test("tray bootstrap: cancellation invalidates scheduled navigation (tray-modeless-2026-10-02)",
	_TBPT_CancelInvalidatesScheduledMenu)
Test("tray bootstrap: real native commands have no loading step (tray-native-2026-10-02)",
	_TBPT_NativeRootHasNoLoadingStep)
Test("tray bootstrap: first-run setup owns early clicks (tray-modeless-2026-10-02)",
	_TBPT_OnboardingOwnsEarlyClick)
Test("tray bootstrap: early clicks use the actual native root (tray-native-2026-10-02)",
	_TBPT_EarlyNativeClickUsesTheActualRoot)
Test("tray bootstrap: invalid label is complete-or-absent (ahk-009-tray-bootstrap-publication)",
	_TBPT_InvalidLabelCannotPartiallyPublish)
Test("tray bootstrap: pre-i18n default truthfully says Starting (ahk-009-tray-bootstrap-publication)",
	_TBSF_WithLocale.Bind("en", _TBPT_DefaultLabelTruthfullySignalsStartup))
Test("tray bootstrap: failed detached build retains bootstrap until complete root (ahk-009-tray-bootstrap-publication)",
	_TBPT_BuildFailureRetainsBootstrapUntilCompletePublish)

_TBSF_WithLocale(Code, Body) {
	global _SharedDir, _I18nLocale, _I18nCache, _I18nCacheLoaded, _I18nCacheEn,
		_I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded, _I18nFallbacksWarmed
	Saved := [_I18nLocale, _I18nCache, _I18nCacheLoaded, _I18nCacheEn,
		_I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded, _I18nFallbacksWarmed]
	try {
		_I18nLocale := Code
		_I18nCache := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\" . Code . ".json", "UTF-8")))
		_I18nCacheLoaded := true
		_I18nCacheEn := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\en.json", "UTF-8")))
		_I18nCacheEnLoaded := true
		_I18nCacheFr := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\fr.json", "UTF-8")))
		_I18nCacheFrLoaded := true
		_I18nFallbacksWarmed := true
		return Body.Call()
	} finally {
		_I18nLocale := Saved[1], _I18nCache := Saved[2], _I18nCacheLoaded := Saved[3]
		_I18nCacheEn := Saved[4], _I18nCacheEnLoaded := Saved[5]
		_I18nCacheFr := Saved[6], _I18nCacheFrLoaded := Saved[7], _I18nFallbacksWarmed := Saved[8]
	}
}

/** Gives the real registration owner isolated state and restores every ledger. */
_TBSF_WithDispatcher(Body) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch,
		_MenuDispatchTokens, _MenuDispatchTokenCounter, _MenuDispatchClickSequences,
		_MenuDispatchOwnerHandles
	Saved := [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch,
		_MenuDispatchTokens, _MenuDispatchTokenCounter, _MenuDispatchClickSequences,
		_MenuDispatchOwnerHandles]
	try {
		_MenuDispatchCallbacks := Map(), _MenuDispatchLastFire := Map()
		_MenuDispatchTokens := Map(), _MenuDispatchClickSequences := Map()
		_MenuDispatchOwnerHandles := Map()
		return Body.Call()
	} finally {
		_MenuDispatchCallbacks := Saved[1], _MenuDispatchLastFire := Saved[2]
		_MenuDispatcherEpoch := Saved[3], _MenuDispatchTokens := Saved[4]
		_MenuDispatchTokenCounter := Saved[5], _MenuDispatchClickSequences := Saved[6]
		_MenuDispatchOwnerHandles := Saved[7]
	}
}

_TBSF_NativeLabelAt(NativeMenu, Index) {
	Text := Buffer(2048, 0)
	Read := DllCall("GetMenuStringW", "ptr", NativeMenu.Handle, "uint", Index,
		"ptr", Text, "int", 1024, "uint", 0x400)
	AssertTrue(Read > 0, "the genuine Win32 startup label receipt must exist")
	return StrGet(Text, "UTF-16")
}


_TBPI_FrozenCaptions() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\startup_bootstrap_captions.json", "UTF-8"))
	AssertEqual(21, Corpus["expected"].Count)
	for Code, Vector in Corpus["expected"]
		_TBSF_WithLocale(Code, _TBSF_WithDispatcher.Bind(_TBPI_FrozenCaptionsBody.Bind(Vector)))
}

_TBPI_FrozenCaptionsBody(Vector) {
	global _MenuDispatchCallbacks
	Native := Menu(), Intent := []
	try {
		AssertTrue(_InstallNativeStartupTray((Id, *) => Intent.Push(Id), Native))
		AssertEqual(3, TrayMenuItemCount(Native))
		for Index, Expected in Vector["commands"] {
			AssertEqual(Expected, _TBSF_NativeLabelAt(Native, Index - 1))
			Flags := DllCall("GetMenuState", "ptr", Native.Handle, "uint", Index - 1, "uint", 0x400, "uint")
			Assert(Flags != 0xFFFFFFFF)
			AssertEqual(0, Flags & 0x13)
			ItemId := DllCall("GetMenuItemID", "ptr", Native.Handle, "int", Index - 1, "uint")
			AssertTrue(_MenuDispatchCallbacks.Has(ItemId))
			Callback := _MenuDispatchCallbacks[ItemId]
			AssertTrue(Callback is MenuStartupSafeCommand)
			Callback.Call()
			AssertEqual(["suspend", "reload", "quit"][Index], Intent[Index])
		}
		AssertEqual(3, Intent.Length)
		AssertTrue(_InstallSafeBootstrapTray(, Native))
		AssertEqual(1, TrayMenuItemCount(Native))
		AssertEqual(Vector["inert"], _TBSF_NativeLabelAt(Native, 0))
		Flags := DllCall("GetMenuState", "ptr", Native.Handle, "uint", 0, "uint", 0x400, "uint")
		Assert(Flags != 0xFFFFFFFF && (Flags & 0x3) != 0)
	} finally {
		Native.Delete()
		MenuDispatcher_PruneMenu(Native)
	}
}

/** Real source unavailability cannot retire compiled emergency command ownership. */
_TBPI_UnavailableLiveSource() {
	return _TBSF_WithLocale("en", _TBPI_UnavailableLiveSourceBody)
}

_TBPI_UnavailableLiveSourceBody() {
	global _SharedDir, _MM_MANIFEST_ROOT_CACHE
	SavedDir := _SharedDir, SavedRoot := _MM_MANIFEST_ROOT_CACHE
	CanonicalBytes := FileRead(_SharedDir . "\menu\_generated\menu_manifest.json", "UTF-8")
	Private := A_Temp . "\ergopti-startup-authority-" . A_TickCount
	DirCreate(Private . "\menu\_generated")
	try {
		_SharedDir := Private
		for Kind in ["missing", "empty", "malformed", "read-locked"] {
			FilePath := Private . "\menu\_generated\menu_manifest.json"
			if FileExist(FilePath)
				FileDelete(FilePath)
			if Kind != "missing"
				FileAppend(Kind == "empty" ? "" : Kind == "read-locked" ? CanonicalBytes : "{invalid-json", FilePath, "UTF-8")
			Lock := 0
			try {
				if Kind == "read-locked" {
					Lock := DllCall("CreateFileW", "str", FilePath, "uint", 0x80000000,
						"uint", 0, "ptr", 0, "uint", 3, "uint", 0x80, "ptr", 0, "ptr")
					Assert(Lock != 0 && Lock != -1, "actual exclusive read owner must exist")
				}
				_MM_MANIFEST_ROOT_CACHE := false
				AssertFalse(_MM_GetManifestRoot(), "actual live loader must refuse " . Kind)
				_TBSF_WithDispatcher(_TBPI_UnavailableNativeBody)
				AssertFalse(_MM_MANIFEST_ROOT_CACHE,
					"startup recovery must not invent successful live-manifest admission")
			} finally {
				if Lock != 0 && Lock != -1
					AssertEqual(1, DllCall("CloseHandle", "ptr", Lock), "exact native read owner must retire")
			}
		}
	} finally {
		_SharedDir := SavedDir, _MM_MANIFEST_ROOT_CACHE := SavedRoot
		DirDelete(Private, true)
	}
}

_TBPI_UnavailableNativeBody() {
	Native := Menu(), Intent := []
	try {
		AssertTrue(_InstallNativeStartupTray((Id, *) => Intent.Push(Id), Native))
		AssertEqual(3, TrayMenuItemCount(Native))
		AssertEqual("⏸︎ Suspend", _TBSF_NativeLabelAt(Native, 0))
		AssertEqual("🔄 Reload", _TBSF_NativeLabelAt(Native, 1))
		AssertEqual("⏹ Quit", _TBSF_NativeLabelAt(Native, 2))
	} finally {
		Native.Delete()
		MenuDispatcher_PruneMenu(Native)
	}
}

/** Withdraw the genuine normal source and prove recovery is not its admission. */
_TBPI_NormalWithdrawalIsSeparate() {
	Root := _MM_GetManifestRoot()
	AssertTrue(Root is Map && Root.Has("top_level"))
	Original := Root["top_level"], Withdrawn := []
	for Row in Original {
		if !(Row is Map) || Row.Get("id", "") != "reload" || !_MR_IsForAhk(Row)
			Withdrawn.Push(Row)
	}
	try {
		Root["top_level"] := Withdrawn
		AssertFalse(MenuRenderer_CommandRow("top_level", "reload", Map("reload", (*) => true)),
			"present withdrawn normal command must refuse, never use recovery as its result")
		_TBSF_WithLocale("en", _TBSF_WithDispatcher.Bind(_TBPI_UnavailableNativeBody))
		AssertFalse(MenuRenderer_CommandRow("top_level", "reload", Map("reload", (*) => true)),
			"actual recovery publication cannot manufacture the missing live source")
	} finally Root["top_level"] := Original
	AssertTrue(MenuRenderer_CommandRow("top_level", "reload", Map("reload", (*) => true)) is Map,
		"exact normal source repair restores its own admission")
}

Test("startup immutable authority: genuine21caption/native callback receipts", _TBPI_FrozenCaptions)
Test("startup immutable authority: actual missing locked empty malformed live sources retain emergency root", _TBPI_UnavailableLiveSource)
Test("startup immutable authority: normal source withdrawal refuses independently of recovery", _TBPI_NormalWithdrawalIsSeparate)

/** The unique native publication owner follows the adapter boundary. */
_TBPT_NativeOwnerIsAdapter() {
	Expected := _DriverProductionFileForSymbol("TrayMenuItemCount")
	SplitPath(Expected, , &Directory)
	SplitPath(Directory, &Folder)
	AssertEqual("adapters", Folder,
		"the native menu primitive must retain its actual adapter owner")
	for Name in ["_InstallSafeBootstrapTray", "_TrayBootstrapNoOp"] {
		AssertEqual(Expected, _DriverProductionFileForSymbol(Name),
			"the complete operation must belong to the native menu adapter")
		Assert(_DriverFuncBody(Name) != "",
			"the adapter export must retain its actual authored function body")
	}
}

class _TBPT_FailingNativeMenu extends _TBPT_FakeMenu {
	__New() {
		super.__New()
		this.Failure := Error("owned bootstrap publication failure")
		this.DeleteCritical := 0
		this.AddCritical := 0
	}

	Delete() {
		this.DeleteCritical := A_IsCritical
		super.Delete()
	}

	Add(Label, Callback) {
		this.AddCritical := A_IsCritical
		super.Add(Label, Callback)
		throw this.Failure
	}
}

/** Moving the operation retains its original failure and caller critical state. */
_TBPT_NativeFailureRestoresCritical() {
	Original := Critical("Off")
	try {
		for Setting in [0, 73] {
			Critical(Setting)
			MenuPort := _TBPT_FailingNativeMenu(), Received := false
			try _InstallSafeBootstrapTray("Starting…", MenuPort)
			catch as Err
				Received := Err
			AssertTrue(Received == MenuPort.Failure,
				"the exact native publication error must reach the caller")
			AssertEqual(Setting, A_IsCritical,
				"both disabled and enabled caller critical states must be restored")
			AssertTrue(MenuPort.DeleteCritical > 0 && MenuPort.AddCritical > 0,
				"retirement and replacement must stay inside the critical transaction")
			AssertEqual(1, MenuPort.DeleteCalls)
			AssertEqual(1, MenuPort.AddCalls)
			AssertEqual(0, MenuPort.DisableCalls,
				"a failed native Add must not reach a false disabled-row acknowledgment")
		}
	} finally Critical(Original)
}

Test("startup native adapter: unique complete publication owner", _TBPT_NativeOwnerIsAdapter)
Test("startup native adapter: original failure and caller critical state survive publication", _TBPT_NativeFailureRestoresCritical)


_TBPR_Schedule(State, Callback, Delay) {
	AssertEqual(-1, Delay, "startup delivery retains a one-shot native period")
	State["attempts"] += 1
	if State["retain_before_failure"] || !State["refuse"]
		State["timers"].Push(Callback)
	if State["refuse"]
		throw State["failure"]
}

_TBPR_CommandRequestFailure(Id) {
	State := Map("refuse", true, "retain_before_failure", false, "attempts", 0,
		"timers", [], "calls", [], "failure", Error("Private startup scheduler refusal."))
	Owner := TrayStartupCommands(() => Id == "quit", (Command) => State["calls"].Push(Command),
		_TBPR_Schedule.Bind(State))
	try {
		Caught := 0
		try Owner.Request(Id)
		catch Any as Failure
			Caught := Failure
		AssertTrue(Caught == State["failure"], "the exact admission error must propagate")
		AssertEqual(0, State["calls"].Length)
		AssertEqual("", Owner.Pending,
			"an unadmitted request cannot permanently reserve the startup command owner")
		State["refuse"] := false
		AssertTrue(Owner.Request(Id), "the caller must be able to retry after a native admission refusal")
		AssertEqual(1, State["timers"].Length)
		State["timers"][1].Call()
		AssertEqual(1, State["calls"].Length)
		AssertEqual(Id, State["calls"][1])
	} finally Owner.Retire()
}
for _TBPR_Command in ["reload", "quit"]
	Test("tray startup: failed " . _TBPR_Command . " scheduling leaves admission retryable (tray-startup-schedule-refusal)",
		_TBPR_CommandRequestFailure.Bind(_TBPR_Command))

_TBPR_AcceptedCommandKeepsIntent() {
	State := Map("ready", false, "refuse", true, "retain_before_failure", false, "attempts", 0,
		"timers", [], "calls", [], "failure", Error("Private startup scheduler refusal."))
	Owner := TrayStartupCommands(() => State["ready"], (Command) => State["calls"].Push(Command),
		_TBPR_Schedule.Bind(State))
	try {
		AssertTrue(Owner.Request("suspend"))
		AssertEqual(0, State["attempts"], "accepted cold suspension waits for actual readiness")
		State["ready"] := true
		Caught := 0
		try Owner.NotifyReady()
		catch Any as Failure
			Caught := Failure
		AssertTrue(Caught == State["failure"])
		AssertEqual("suspend", Owner.Pending,
			"failure to deliver a previously accepted command must retain its original intent")
		AssertFalse(Owner.Request("reload"), "a new command cannot replace that accepted intent")
		State["refuse"] := false
		AssertTrue(Owner.NotifyReady())
		State["timers"][1].Call()
		AssertEqual(1, State["calls"].Length)
		AssertEqual("suspend", State["calls"][1])
	} finally Owner.Retire()
}
Test("tray startup: failed delivery keeps an already accepted command (tray-startup-schedule-refusal)",
	_TBPR_AcceptedCommandKeepsIntent)

_TBPR_ClickScheduleFailure(RetainBeforeFailure) {
	State := Map("ready", false, "refuse", true, "retain_before_failure", RetainBeforeFailure,
		"attempts", 0, "timers", [], "shown", 0, "failure", Error("Private startup scheduler refusal."))
	Owner := TrayStartupClick(() => State["ready"], () => State["shown"] += 1,
		_TBPR_Schedule.Bind(State), (*) => 0)
	try {
		AssertEqual(0, Owner.OnTrayMessage(0, 0x205, 0x404, 0))
		AssertTrue(Owner.Pending)
		State["ready"] := true
		Caught := 0
		try Owner.NotifyReady()
		catch Any as Failure
			Caught := Failure
		AssertTrue(Caught == State["failure"], "the actual scheduling failure remains visible")
		AssertTrue(Owner.Pending, "failed readiness delivery cannot lose the retained native menu request")
		AssertFalse(Owner.Scheduled, "failure cannot counterfeit a scheduled native callback")
		if RetainBeforeFailure {
			State["timers"][1].Call()
			AssertEqual(0, State["shown"], "a callback retained by the failed admission has no display authority")
		}
		State["refuse"] := false
		AssertTrue(Owner.NotifyReady(), "readiness can retry the same accepted menu request")
		State["timers"][State["timers"].Length].Call()
		AssertEqual(1, State["shown"], "the successful retry displays the actual request once")
		AssertFalse(Owner.Pending)
		AssertFalse(Owner.Scheduled)
	} finally Owner.CancelPending()
}
for _TBPR_RetainBeforeFailure in [false, true]
	Test("tray startup: failed native menu scheduling retries after partial=" . _TBPR_RetainBeforeFailure
		. " admission (tray-startup-schedule-refusal)", _TBPR_ClickScheduleFailure.Bind(_TBPR_RetainBeforeFailure))


_TBPR_ReentrantCommand(State, Id) {
	State["calls"].Push(Id)
	if State["calls"].Length == 1
		AssertTrue(State["owner"].Request(Id), "the completed request may admit a distinct successor with the same command id")
}

_TBPR_ReentrantSchedule(State, Callback, Delay) {
	State["attempts"] += 1
	if State["attempts"] == 1 {
		State["owner"].Dispatch()
		throw State["failure"]
	}
	State["timers"].Push(Callback)
}

_TBPR_ReentrantRequestKeepsSuccessor() {
	State := Map("owner", 0, "calls", [], "timers", [], "attempts", 0,
		"failure", Error("Private first startup scheduler refusal."))
	Owner := TrayStartupCommands(() => true, _TBPR_ReentrantCommand.Bind(State),
		_TBPR_ReentrantSchedule.Bind(State))
	State["owner"] := Owner
	try {
		Caught := 0
		try Owner.Request("reload")
		catch Any as Failure
			Caught := Failure
		AssertTrue(Caught == State["failure"])
		AssertEqual(1, State["calls"].Length)
		AssertEqual("reload", Owner.Pending,
			"rollback of the older admission cannot erase a new request carrying the same command id")
		AssertEqual(1, State["timers"].Length)
		State["timers"][1].Call()
		AssertEqual(2, State["calls"].Length)
		AssertEqual("", Owner.Pending)
	} finally {
		Owner.Retire()
		State["owner"] := 0
		State["timers"] := []
	}
}
Test("tray startup: failed admission preserves a reentrant same-id successor (tray-startup-recovery-edges)",
	_TBPR_ReentrantRequestKeepsSuccessor)

_TBPR_CancelingSchedule(State, Callback, Delay) {
	State["callback"] := Callback
	State["owner"].CancelPending()
	throw State["failure"]
}

_TBPR_ClickCancellationWinsFailure() {
	State := Map("ready", false, "shown", 0, "owner", 0, "callback", 0,
		"failure", Error("Private cancelled scheduler refusal."))
	Owner := TrayStartupClick(() => State["ready"], () => State["shown"] += 1,
		_TBPR_CancelingSchedule.Bind(State), (*) => 0)
	State["owner"] := Owner
	try {
		Owner.OnTrayMessage(0, 0x205, 0x404, 0)
		State["ready"] := true
		Caught := 0
		try Owner.NotifyReady()
		catch Any as Failure
			Caught := Failure
		AssertTrue(Caught == State["failure"])
		AssertFalse(Owner.Pending, "explicit cancellation cannot be undone by an older failed admission")
		AssertFalse(Owner.Scheduled)
		AssertFalse(Owner.NotifyReady(), "a cancelled user request cannot be rescheduled")
		State["callback"].Call()
		AssertEqual(0, State["shown"], "the old queued callback remains inert after cancellation")
	} finally {
		Owner.CancelPending()
		State["owner"] := 0, State["callback"] := 0
	}
}
Test("tray startup: explicit cancellation wins over scheduler rollback (tray-startup-recovery-edges)",
	_TBPR_ClickCancellationWinsFailure)

_TBPR_ClickUnreadinessRetainsRequest() {
	State := Map("ready", false, "shown", 0, "timers", [])
	Owner := TrayStartupClick(() => State["ready"], () => State["shown"] += 1,
		(Fn, Delay) => State["timers"].Push(Fn), (*) => 0)
	try {
		Owner.OnTrayMessage(0, 0x205, 0x404, 0)
		State["ready"] := true
		AssertTrue(Owner.NotifyReady())
		State["ready"] := false
		State["timers"][1].Call()
		AssertEqual(0, State["shown"], "native navigation waits while root publication is unavailable")
		AssertTrue(Owner.Pending, "temporary unreadiness must retain the actual accepted request")
		AssertFalse(Owner.Scheduled, "the completed one-shot cannot remain a counterfeit native owner")
		State["ready"] := true
		AssertTrue(Owner.NotifyReady(), "the next actual root publication must release the retained request")
		State["timers"][2].Call()
		AssertEqual(1, State["shown"])
		AssertFalse(Owner.Pending)
		AssertFalse(Owner.Scheduled)
	} finally {
		Owner.CancelPending()
		State["timers"] := []
	}
}
Test("tray startup: temporary unreadiness retains deferred native navigation (tray-startup-recovery-edges)",
	_TBPR_ClickUnreadinessRetainsRequest)

_TBPT_StartupLocales() {
	AssertThrows(() => SharedStartupTrayProjection(5), "a locale is a text")
	AssertEqual("en", SharedStartupTrayProjection("xx")["locale"], "a language without its own words starts in English")
	AssertEqual("fr", SharedStartupTrayProjection("fr")["locale"])
}
Test("tray bootstrap: an unknown language starts in English", _TBPT_StartupLocales)
