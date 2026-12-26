; tests/unit/ai/ui_mutation/test_actions_lifecycle.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions bridge, model and resume
; DESCRIPTION:
; Bridge start gates, installed-model correction, resume replay and the app
; exclusion picker.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ===============================
; ===============================
; ======= 1/ Bridge Start =======
; ===============================
; ===============================

_AMA_BridgeOpen() {
	global _LLM_Deps_State, _LLM_Bridge_Active, _PrefixInputHook, _LLM_Menu, _LLM_Engine
	H := _AMA_Open()
	_LLM_Deps_State := "ready"
	; An already active bridge re-initializes its engine and installs no hook.
	_LLM_Bridge_Active := true
	_PrefixInputHook := 0
	LLM_SetInstalledTagsCache(["ama-model"])
	_LLM_Menu["bridge_pending"] := true
	_LLM_Engine["model"] := "ama-untouched"
	_AMA_Forget(H)
	return H
}

; A remote entry the lifecycle accepts.
_AMA_UsableEntry() {
	global _LLM_Menu, LLM_API_PROVIDERS
	for Provider, _ in LLM_API_PROVIDERS {
		_LLM_Menu["api_entries"] := [Map("Id", "ama", "Name", "ama", "Provider", Provider,
			"BaseUrl", "http://127.0.0.1:9/v1", "Token", "", "Model", "ama-remote")]
		_LLM_Menu["api_entry_id"] := "ama"
		if _LLM_Menu_SelectedApiEntryIsUsable()
			return true
	}
	return false
}

_AMA_BridgeGates() {
	global _LLM_Menu, _LLM_Engine, _LLM_Deps_State
	H := _AMA_BridgeOpen()
	try {
		Untouched(What) {
			AssertEqual("ama-untouched", _LLM_Engine["model"], What)
			AssertTrue(_LLM_Menu["bridge_pending"], What)
			AssertEqual(0, _AMA_Logged(H, "Bridge started"), What)
		}
		Suspend(true)
		AssertEqual("", LLM_Menu_TryStartBridge())
		Suspend(false)
		AssertTrue(_LLM_Menu["bootstrap_pending"], "a paused start is replayed")
		Untouched("paused")
		_LLM_Menu["bootstrap_pending"] := false
		_LLM_Menu["enabled"] := false
		AssertEqual(false, LLM_Menu_TryStartBridge())
		Untouched("AI off")
		_LLM_Menu["enabled"] := true
		_LLM_Deps_State := "pending"
		AssertEqual("", LLM_Menu_TryStartBridge())
		Untouched("daemon not ready")
		AssertFalse(_LLM_Menu["bootstrap_pending"])
		_LLM_Menu["backend"] := "api"
		AssertEqual(false, LLM_Menu_TryStartBridge())
		Untouched("no usable remote entry")

		AssertTrue(_AMA_UsableEntry(), "precondition: a usable remote entry")
		_AMA_Forget(H)
		AssertEqual(true, LLM_Menu_TryStartBridge(), "a remote backend ignores the local daemon")
		AssertFalse(_LLM_Menu["bridge_pending"])
		AssertEqual("ama-model", _LLM_Engine["model"])
		AssertEqual(1, _AMA_Logged(H, "Bridge started — model: ama-model, tag: "
			. LLM_ResolveOllamaTag("ama-model") . " (HookDispatcher until PrefixWatcher)."))
	} finally _AMA_Close(H)
}
Test("ai-actions: the bridge starts only once its backend can answer", _AMA_BridgeGates)

_AMA_BridgeOllama() {
	global _LLM_Menu, _LLM_Engine, _PrefixInputHook, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	global _LLM_Bridge_DispatcherCharFn, _LLM_Bridge_DispatcherKeyFn
	H := _AMA_BridgeOpen()
	try {
		AssertEqual(true, LLM_Menu_TryStartBridge())
		AssertFalse(_LLM_Menu["bridge_pending"])
		AssertEqual("ama-model", _LLM_Engine["model"])
		AssertEqual(1, _AMA_Logged(H, "(HookDispatcher until PrefixWatcher)."))

		; With the prefix watcher up, its hook replaces the fallback subscriptions.
		_LLM_Bridge_RegisterDispatcherFallback()
		AssertTrue(_AMA_Subscribed(_LLM_Bridge_DispatcherCharFn), "precondition: the fallback is subscribed")
		_PrefixInputHook := {}
		_AMA_Forget(H)
		AssertEqual(true, LLM_Menu_TryStartBridge())
		AssertFalse(_AMA_Subscribed(_LLM_Bridge_DispatcherCharFn), "the watcher takes over")
		AssertEqual(1, _AMA_Logged(H, "Bridge started — model: ama-model, tag: "
			. LLM_ResolveOllamaTag("ama-model") . " (PrefixWatcher hook)."))
		AssertEqual(0, _AMA_Logged(H, "HookDispatcher until"))

		; A model not ready leaves the bridge stopped.
		_LLM_InstalledTagsCache := unset
		_LLM_InstalledTagsCacheAt := A_TickCount
		_LLM_Engine["model"] := "ama-untouched"
		_AMA_Forget(H)
		AssertEqual(false, LLM_Menu_TryStartBridge())
		AssertEqual(false, LLM_Menu_StartBridge())
		AssertEqual("ama-untouched", _LLM_Engine["model"])
		AssertEqual(0, _AMA_Logged(H, "Bridge started"))

		_AMA_Forget(H)
		Suspend(true)
		AssertEqual("", LLM_Menu_StartBridge())
		Suspend(false)
		AssertTrue(_LLM_Menu["bootstrap_pending"])
		AssertEqual(0, _AMA_Logged(H, "Bridge started"))
	} finally {
		_LLM_Bridge_UnregisterDispatcherFallback()
		_AMA_Close(H)
	}
}
Test("ai-actions: the local bridge follows the prefix watcher and the model", _AMA_BridgeOllama)

_AMA_Subscribed(Callback) {
	for Event, Callbacks in HookDispatcher._subscribers {
		for Item in Callbacks {
			if Item == Callback
				return true
		}
	}
	return false
}





; ==================================
; ==================================
; ======= 2/ Installed Model =======
; ==================================
; ==================================

_AMA_ModelOpen(Model, Tags) {
	global _LLM_Menu, _LLM_Deps_State
	H := _AMA_Open("[llm]`nenabled = true`n")
	_LLM_Deps_State := "ready"
	_LLM_Menu["model"] := Model
	LLM_SetInstalledTagsCache(Tags)
	_AMA_Forget(H)
	return H
}

_AMA_ModelGates() {
	global _LLM_Menu, _LLM_Deps_State, _DriverInputInitPending
	H := _AMA_ModelOpen("ama-missing", ["ama-installed:1b"])
	try {
		Skipped(What) {
			AssertEqual(true, LLM_Menu_EnsureModelReady(), What)
			AssertEqual("ama-missing", _LLM_Menu["model"], What)
			AssertEqual(0, H.Builds.Length, What)
		}
		_DriverInputInitPending := true
		Skipped("boot input not ready")
		_DriverInputInitPending := false
		_LLM_Menu["backend"] := "api"
		Skipped("remote backend")
		_LLM_Menu["backend"] := "ollama"
		_LLM_Menu["enabled"] := false
		Skipped("AI off")
		_LLM_Menu.Delete("enabled")
		Skipped("switch unknown")
		_LLM_Menu["enabled"] := true
		_LLM_Deps_State := "pending"
		Skipped("daemon not confirmed")
	} finally _AMA_Close(H)
}
Test("ai-actions: no model is corrected before it can be checked", _AMA_ModelGates)

_AMA_ModelWaitsForTags() {
	global _LLM_Menu, _LLM_Deps_State, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	H := _AMA_Open()
	try {
		_LLM_Deps_State := "ready"
		Witness := _AMA_Witness()
		Witness["backend"] := "ollama"
		_LLM_Menu := Witness
		_LLM_InstalledTagsCache := unset
		; A recent stamp keeps the fired probe from reaching the daemon.
		_LLM_InstalledTagsCacheAt := A_TickCount
		Witness.Reads := 0
		AssertEqual(false, LLM_Menu_EnsureModelReady())
		AssertEqual(2, Witness.Reads, "the check asks the installed-model probe for the list")
		AssertEqual(0, H.Builds.Length)
	} finally _AMA_Close(H)
}
Test("ai-actions: an unknown model list defers the check and asks for it", _AMA_ModelWaitsForTags)

_AMA_ModelInstalled() {
	global _LLM_Menu
	H := _AMA_ModelOpen("ama-model", ["ama-model"])
	try {
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual("ama-model", _LLM_Menu["model"])
		AssertEqual(0, H.Builds.Length, "an installed model commits nothing")
		AssertEqual(0, _AMA_Logged(H, "LLMObservation"))
	} finally _AMA_Close(H)
}
Test("ai-actions: an installed model is left alone", _AMA_ModelInstalled)

_AMA_ModelDefault() {
	global _LLM_Menu
	Default := _LLM_DefaultFor("llm_model", _LLM_LOCAL_DEFAULTS["llm_model"])
	H := _AMA_ModelOpen("", [_LLM_ResolveOllamaTagCore(Default, false)])
	try {
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual(Default, _LLM_Menu["model"], "an empty choice records the installed default")
		AssertEqual(Default, _AMA_Persisted(H, "llm.models.ollama"))
		AssertEqual("model_committed", H.Builds[1])
		AssertEqual(0, _AMA_Logged(H, "is not installed"))
	} finally _AMA_Close(H)
}
Test("ai-actions: an empty model choice adopts the installed default", _AMA_ModelDefault)

_AMA_ModelNothingInstalled() {
	global _LLM_Menu
	H := _AMA_ModelOpen("ama-missing", [])
	try {
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual("ama-missing", _LLM_Menu["model"])
		AssertEqual(0, H.Builds.Length)
		AssertEqual(0, _AMA_Logged(H, "LLMObservation"))
	} finally _AMA_Close(H)
}
Test("ai-actions: with nothing installed the choice is kept", _AMA_ModelNothingInstalled)

_AMA_ModelReplaced() {
	global _LLM_Menu, _ConfigBootReadFailed
	H := _AMA_ModelOpen("ama-missing", ["ama-installed:1b"])
	try {
		_ConfigBootReadFailed := true
		AssertEqual(false, LLM_Menu_EnsureModelReady(), "a refused correction is not ready")
		AssertEqual("ama-missing", _LLM_Menu["model"])
		AssertEqual(1, _AMA_Logged(H, "Could not persist the installed LLM model correction:"))
		AssertEqual(0, _AMA_Logged(H, "is not installed"))

		_ConfigBootReadFailed := false
		Replacement := LLM_PickBestInstalledDisplayName()
		_AMA_Forget(H)
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual(Replacement, _LLM_Menu["model"])
		AssertEqual(Replacement, _AMA_Persisted(H, "llm.models.ollama"))
		AssertEqual("model_committed", H.Builds[1])
		AssertEqual(1, _AMA_Logged(H, "Model 'ama-missing' (tag '"
			. _LLM_ResolveOllamaTagCore("ama-missing", false) . "') is not installed — switched to '"
			. Replacement . "' (tag '" . _LLM_ResolveOllamaTagCore(Replacement, false) . "')."))
	} finally _AMA_Close(H)
}
Test("ai-actions: a missing model is replaced by an installed one", _AMA_ModelReplaced)

_AMA_ModelDefaultRefused() {
	global _LLM_Menu, _ConfigBootReadFailed
	Default := _LLM_DefaultFor("llm_model", _LLM_LOCAL_DEFAULTS["llm_model"])
	H := _AMA_ModelOpen("", [_LLM_ResolveOllamaTagCore(Default, false)])
	try {
		_ConfigBootReadFailed := true
		AssertEqual(false, LLM_Menu_EnsureModelReady())
		AssertEqual("", _LLM_Menu["model"])
		AssertEqual(1, _AMA_Logged(H, "Could not persist the default installed LLM model:"))
	} finally _AMA_Close(H)
}
Test("ai-actions: a refused default adoption is reported", _AMA_ModelDefaultRefused)





; ================================
; ================================
; ======= 3/ Resume Replay =======
; ================================
; ================================

_AMA_ResumeReplays() {
	global _LLM_Menu, _LLM_MenuBuildCoordinator, _LLM_LocalServerPanel, _LLM_Menu_Loaded
	global _LLM_Menu_RuntimeActivated, _LLM_Menu_DeleteReconcilePending
	global _LLM_Menu_FirstRestoreHotkeysDeferred, _LLM_Menu_HotkeysAwaitEnable
	H := _AMA_Open()
	Saved := {Panel: _LLM_LocalServerPanel, Loaded: _LLM_Menu_Loaded, Runtime: _LLM_Menu_RuntimeActivated,
		Deferred: _LLM_Menu_FirstRestoreHotkeysDeferred, Await: _LLM_Menu_HotkeysAwaitEnable}
	try {
		Resumed := []
		Panel := {base: LLM_LocalServerPanel.Prototype}
		Panel.DefineProp("ResumeRequested", {Call: (*) => Resumed.Push(1)})
		_LLM_LocalServerPanel := Panel
		_LLM_Menu_Loaded := true
		_LLM_Menu_RuntimeActivated := true
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		_LLM_Menu_HotkeysAwaitEnable := false
		_LLM_Menu_DeleteReconcilePending[1] := Map("name", "ama-doomed", "tag", "ama:doomed",
			"has_result", true, "ok", false)
		_LLM_MenuBuildCoordinator.RequestedGeneration := 1
		_LLM_Menu["enabled"] := false
		_LLM_Menu["bootstrap_pending"] := true
		Epoch := _AMA_Epoch()

		Suspend(true)
		LLM_Menu_OnResume()
		Suspend(false)
		AssertEqual(0, Resumed.Length, "a still paused driver replays nothing")
		AssertTrue(_LLM_Menu["bootstrap_pending"])
		AssertTrue(_LLM_Menu_FirstRestoreHotkeysDeferred)
		AssertEqual(1, _LLM_Menu_DeleteReconcilePending.Count)
		AssertEqual(0, H.Builds.Length)

		_AMA_Forget(H)
		LLM_Menu_OnResume()
		AssertFalse(_LLM_Menu_FirstRestoreHotkeysDeferred, "the deferred hotkeys are serviced")
		AssertTrue(_LLM_Menu_HotkeysAwaitEnable)
		AssertEqual(1, Resumed.Length, "local servers are resumed")
		AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count, "deletions are reconciled")
		AssertEqual(1, _AMA_Logged(H, "Model cache delete failed for 'ama-doomed'"))
		AssertTrue(H.Builds.Length >= 1, "held repaints are published")
		AssertFalse(_LLM_Menu["bootstrap_pending"])
		AssertEqual(Epoch, _AMA_Epoch(), "nothing is bootstrapped with the AI off")
	} finally {
		_LLM_LocalServerPanel := Saved.Panel, _LLM_Menu_Loaded := Saved.Loaded
		_LLM_Menu_RuntimeActivated := Saved.Runtime
		_LLM_Menu_FirstRestoreHotkeysDeferred := Saved.Deferred, _LLM_Menu_HotkeysAwaitEnable := Saved.Await
		_AMA_Close(H)
	}
}
Test("ai-actions: a resume replays every deferred owner and only then", _AMA_ResumeReplays)

_AMA_ResumeServicesBuilds() {
	global _LLM_MenuBuildCoordinator, _LLM_Menu
	H := _AMA_Open()
	try {
		_LLM_MenuBuildCoordinator.RequestedGeneration := 1
		_LLM_Menu["enabled"] := false
		_AMA_Forget(H)
		LLM_Menu_OnResume()
		AssertEqual(1, H.Builds.Length, "the held repaint runs on resume")
	} finally _AMA_Close(H)
}
Test("ai-actions: a resume publishes the held repaint", _AMA_ResumeServicesBuilds)

_AMA_ResumeBootstraps() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_LLM_Menu["backend"] := "ama-unsupported"
		_LLM_Menu["bootstrap_pending"] := false
		Epoch := _AMA_Epoch()
		LLM_Menu_OnResume()
		AssertEqual(Epoch, _AMA_Epoch(), "nothing pending, nothing scheduled")
		_LLM_Menu["bootstrap_pending"] := true
		_AMA_Forget(H)
		LLM_Menu_OnResume()
		AssertFalse(_LLM_Menu["bootstrap_pending"])
		AssertEqual(Epoch + 1, _AMA_Epoch())
		AssertTrue(_AMA_Await(() => _AMA_Logged(H, "unsupported backend 'ama-unsupported'") == 1))
	} finally _AMA_Close(H)
}
Test("ai-actions: a resume replays one pending bootstrap", _AMA_ResumeBootstraps)




_AMA_ResumeBootstrapStaysSilent() {
	global _LLM_Menu, _LLM_Deps_State, _LLM_Deps_Checking
	H := _AMA_Open()
	try {
		_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
		_LLM_Menu["bootstrap_pending"] := true
		_AMA_Forget(H)
		LLM_Menu_OnResume()
		AssertTrue(_AMA_Await(() => _AMA_Logged(H, "show_ui=false") == 1), "a resume never opens the installer")
	} finally _AMA_Close(H)
}
Test("ai-actions: the replayed bootstrap is silent", _AMA_ResumeBootstrapStaysSilent)





; ================================
; ================================
; ======= 4/ App Exclusion =======
; ================================
; ================================

_AMA_PickerSaveCommits() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		for Durable in [false, true] {
			Receipt := AppPicker_IssueReceipt("llm:disabled_apps", _LLM_Menu["disabled_apps"])
			if Durable
				Receipt["durable_mode"] := true
			App := Durable ? "ama_durable.exe" : "ama_plain.exe"
			_AMA_Forget(H)
			AssertEqual(true, LLM_Menu_OnAppPickerSave([App], Receipt))
			AssertEqual(1, _LLM_Menu["disabled_apps"].Length)
			AssertEqual(App, _LLM_Menu["disabled_apps"][1])
			AssertContains(FSReadUtf8Exact(H.Path), App)
			AssertEqual("standard_committed", H.Builds[1])
			if Durable
				AssertTrue(Receipt["durable_result"]["applied"], "the durable outcome is reported back")
			else
				AssertFalse(Receipt.Has("durable_result"))
		}
		AssertEqual(false, LLM_Menu_OnAppPickerSave(["ama_other.exe"], 0), "no receipt, no change")
		AssertEqual("ama_durable.exe", _LLM_Menu["disabled_apps"][1])
	} finally _AMA_Close(H)
}
Test("ai-actions: the excluded applications are saved for their receipt only", _AMA_PickerSaveCommits)

_AMA_PickerOpens() {
	global _LLM_Menu, _AppPickerActiveReceipts
	H := _AMA_Open("[llm]`nenabled = true`n")
	Window := 0
	try {
		_LLM_Menu["disabled_apps"] := ["ama_keep.exe", "ama_drop.exe"]
		LLM_Menu_OpenAppPicker()
		Receipt := _AppPickerActiveReceipts.Get("llm:disabled_apps", 0)
		AssertTrue(Receipt is Map, "the picker is owned by the AI exclusion list")
		AssertTrue(Receipt.Get("durable_mode", false), "its save is durable")
		List := 0, Ok := 0, Prompt := false
		for Id in WinGetList("ahk_pid " . DllCall("GetCurrentProcessId", "uint")) {
			Candidate := GuiFromHwnd(Id)
			if !(Candidate is Gui) || !InStr(Candidate.Title, t("menu.llm.exclude_from_ai"))
				continue
			Window := Candidate
		}
		AssertTrue(Window is Gui, "the picker carries the exclusion title")
		for Control in Window {
			if Control.Type == "ListView"
				List := Control
			else if Control.Type == "Button" && Control.Text == t("dialog.llm.exclude_ok")
				Ok := Control
			else if Control.Type == "Text" && Control.Text == t("dialog.llm.exclude_prompt")
				Prompt := true
		}
		AssertTrue(Prompt, "the exclusion prompt is shown")
		AssertTrue(IsObject(Ok), "the exclusion confirmation label is used")
		AssertTrue(IsObject(List))
		Row := 0, Checked := Map()
		while Row := List.GetNext(Row, "Checked")
			Checked[List.GetText(Row, 2)] := Row
		AssertEqual(2, Checked.Count, "the current exclusions start checked")
		List.Modify(Checked["ama_drop.exe"], "-Check")
		DllCall("User32\SendMessageW", "Ptr", Ok.Hwnd, "UInt", 0xF5, "Ptr", 0, "Ptr", 0)
		AssertTrue(_AMA_Await(() => _LLM_Menu["disabled_apps"].Length == 1), "OK saves through the AI owner")
		AssertEqual("ama_keep.exe", _LLM_Menu["disabled_apps"][1])
		Window := 0
	} finally {
		if Window is Gui
			try Window.Destroy()
		_AMA_Close(H)
	}
}
Test("ai-actions: the exclusion picker opens on the current list and saves it", _AMA_PickerOpens)
