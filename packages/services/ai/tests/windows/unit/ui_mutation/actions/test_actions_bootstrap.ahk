; tests/unit/ai/ui_mutation/test_actions_bootstrap.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions install and runtime rows
; DESCRIPTION:
; The install warning row, the rescue hotkey and the Ergopti Ollama submenu.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ====================================
; ====================================
; ======= 1/ Warning Row Click =======
; ====================================
; ====================================

_AMA_WarningClickInstalls() {
	global _LLM_Deps_State, _LLM_Deps_Checking
	H := _AMA_Open()
	try {
		_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
		_AMA_Forget(H)
		_LLM_Menu_OnWarningInstallClick()
		AssertEqual(1, _AMA_Logged(H, "Warning row clicked"))
		AssertEqual(1, _AMA_Logged(H, "show_ui=true"), "the row forces the visible install")
		AssertTrue(_LLM_Deps_Checking, "the bootstrap reached the dependency check")
		AssertEqual(1, _AMA_Logged(H, "Scheduling async Ollama reachability check"))
		AssertEqual(1, H.Notices.Length)
		AssertEqual(t("llm.deps.install_launching"), H.Notices[1].Message)
		AssertEqual(t("llm.deps.tray_title"), H.Notices[1].Title)
		AssertEqual(1, H.Notices[1].Flag, "an audible information notice")
		AssertEqual(0, _AMA_Logged(H, "Bootstrap raised"))
	} finally _AMA_Close(H)
}
Test("ai-actions: the install warning row notifies and runs the visible install", _AMA_WarningClickInstalls)

_AMA_WarningClickReportsFailure() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_LLM_Menu := ""
		_AMA_Forget(H)
		_LLM_Menu_OnWarningInstallClick("row", 1, 0)
		AssertEqual(1, _AMA_Logged(H, "Bootstrap raised: "))
		AssertEqual(2, H.Notices.Length)
		AssertEqual(t("llm.deps.install_failed"), H.Notices[2].Message)
		AssertEqual(t("llm.deps.tray_title"), H.Notices[2].Title)
		AssertEqual(3, H.Notices[2].Flag, "an audible error notice")
	} finally _AMA_Close(H)
}
Test("ai-actions: a raising bootstrap is logged and shown as an error", _AMA_WarningClickReportsFailure)





; ================================
; ================================
; ======= 2/ Rescue Hotkey =======
; ================================
; ================================

_AMA_PressRescue(H, Needle) {
	SavedLevel := A_SendLevel
	SendLevel(1)
	try {
		SendEvent("^!+i")
		return _AMA_Await(() => _AMA_Logged(H, Needle) > 0)
	} finally SendLevel(SavedLevel)
}

_AMA_RescueHotkeyRespectsSwitch() {
	global _LLM_Menu, _LLM_Deps_State, _LLM_Deps_Checking
	H := _AMA_Open()
	try {
		_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
		_LLM_Menu["enabled"] := false
		_AMA_Forget(H)
		AssertTrue(_AMA_PressRescue(H, "ignored: the AI is off"), "the armed hotkey must answer")
		AssertEqual(0, H.Notices.Length, "no notice with the AI off")
		AssertEqual(0, _AMA_Logged(H, "CheckAndInstall"), "no probe or install with the AI off")
		AssertFalse(_LLM_Deps_Checking)
		AssertEqual(0, _AMA_Logged(H, "direct install trigger"))

		_LLM_Menu["enabled"] := true
		_AMA_Forget(H)
		AssertTrue(_AMA_PressRescue(H, "show_ui=true"), "the rescue installs visibly")
		AssertEqual(1, _AMA_Logged(H, "direct install trigger"))
		AssertEqual(0, _AMA_Logged(H, "ignored: the AI is off"))
		AssertEqual(1, H.Notices.Length)
		AssertEqual(t("llm.deps.install_launching_hotkey"), H.Notices[1].Message)
		AssertEqual(t("llm.deps.tray_title"), H.Notices[1].Title)
		AssertEqual(1, H.Notices[1].Flag)
	} finally _AMA_Close(H)
}
Test("ai-actions: Ctrl+Alt+Shift+I installs only while the AI is on", _AMA_RescueHotkeyRespectsSwitch)





; ======================================
; ======================================
; ======= 3/ Managed Ollama Rows =======
; ======================================
; ======================================

_AMA_RuntimeRows(Built) {
	Rows := []
	loop TrayMenuItemCount(Built) {
		Position := A_Index - 1
		State := DllCall("GetMenuState", "ptr", Built.Handle, "uint", Position, "uint", 0x400, "uint")
		Id := DllCall("GetMenuItemID", "ptr", Built.Handle, "int", Position, "uint")
		Rows.Push({Label: _CTC_LabelAt(Built, Position), Off: (State & 0x3) != 0,
			Separator: (State & 0x800) != 0, Id: Id})
	}
	return Rows
}

; The rows whose label starts with the translated text of Key.
_AMA_Row(Rows, Key) {
	for Row in Rows {
		if InStr(Row.Label, t("menu.llm.ollama_runtime." . Key), true) == 1
			return Row
	}
	throw Error("Missing managed Ollama row " . Key)
}

_AMA_RuntimeMenuFollowsInstall() {
	Saved := EnvGet("LOCALAPPDATA")
	H := _AMA_Open()
	try {
		EnvSet("LOCALAPPDATA", H.Root)
		for Installed in [false, true] {
			if Installed {
				DirCreate(AppFoldersManagedOllamaRoot() . "\versions\v1")
				FileAppend("x", AppFoldersManagedOllamaRoot() . "\versions\v1\ollama.exe")
			}
			Built := LLM_Menu_BuildOllamaRuntimeMenu()
			try {
				Rows := _AMA_RuntimeRows(Built)
				AssertEqual(Installed, _AMA_Row(Rows, "install").Off)
				for Key in ["start", "repair", "delete_model", "uninstall"]
					AssertEqual(!Installed, _AMA_Row(Rows, Key).Off, Key)
			} finally _CTC_ReleaseMenu(Built)
		}
	} finally {
		EnvSet("LOCALAPPDATA", Saved)
		_AMA_Close(H)
	}
}
Test("ai-actions: the Ollama rows follow whether the managed runtime is installed", _AMA_RuntimeMenuFollowsInstall)

_AMA_RuntimeInvoke(Built, Key) {
	global _MenuDispatchCallbacks
	Id := _AMA_Row(_AMA_RuntimeRows(Built), Key).Id
	Assert(_MenuDispatchCallbacks.Has(Id), Key . " must be bound")
	return _MenuDispatchCallbacks[Id].Call()
}

_AMA_RuntimeRowsRunOwners() {
	global _LLM_Menu, _LLM_Deps_State, _LLM_Deps_Checking
	Saved := EnvGet("LOCALAPPDATA")
	H := _AMA_Open()
	try {
		EnvSet("LOCALAPPDATA", H.Root)
		for Key in ["install", "start", "repair"] {
			_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
			DirCreate(AppFoldersManagedOllamaRoot() . "\versions")
			if Key != "install" {
				DirCreate(AppFoldersManagedOllamaRoot() . "\versions\v1")
				FileOpen(AppFoldersManagedOllamaRoot() . "\versions\v1\ollama.exe", "w").Write("x")
			}
			Built := LLM_Menu_BuildOllamaRuntimeMenu()
			try {
				_AMA_Forget(H)
				_AMA_RuntimeInvoke(Built, Key)
				AssertEqual(1, _AMA_Logged(H, "show_ui=true"), Key . " runs the visible bootstrap")
				AssertEqual(1, _AMA_Logged(H, "Scheduling async Ollama reachability check"), Key)
				AssertEqual(Key == "install" ? 1 : 0, _AMA_Logged(H, "Warning row clicked"), Key)
				AssertEqual(Key == "install" ? 0 : 1, _AMA_Logged(H, "Ollama start or repair asked"), Key)
			} finally _CTC_ReleaseMenu(Built)
		}
		Built := LLM_Menu_BuildOllamaRuntimeMenu()
		try {
			_LLM_Menu["model"] := ""
			_AMA_Forget(H)
			AssertFalse(_AMA_RuntimeInvoke(Built, "delete_model"))
			AssertEqual(1, H.Notices.Length, "the delete row runs the model deletion")
			_AMA_Forget(H)
			AssertFalse(_AMA_RuntimeInvoke(Built, "uninstall"), "a refused confirmation uninstalls nothing")
			AssertEqual(1, H.Dialogs.Length, "the uninstall asks before anything")
			AssertEqual(t("ollama.uninstall.confirm_body"), H.Dialogs[1].Text)
		} finally _CTC_ReleaseMenu(Built)
	} finally {
		EnvSet("LOCALAPPDATA", Saved)
		_AMA_Close(H)
	}
}
Test("ai-actions: each Ollama row runs its own owner", _AMA_RuntimeRowsRunOwners)

_AMA_DeleteModelRow() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_LLM_Menu["model"] := ""
		_AMA_Forget(H)
		AssertFalse(_LLM_Menu_OnOllamaDeleteModel())
		AssertEqual(1, H.Notices.Length)
		AssertEqual(t("menu.llm.ollama_runtime.no_model"), H.Notices[1].Message)
		AssertEqual(t("menu.llm.ollama_runtime.title"), H.Notices[1].Title)
		AssertEqual(0x12, H.Notices[1].Flag, "a silent warning")
		AssertEqual(0, H.Dialogs.Length)

		_LLM_Menu["model"] := "ama-model"
		_AMA_Forget(H)
		AssertFalse(_LLM_Menu_OnOllamaDeleteModel(), "a refused confirmation deletes nothing")
		AssertEqual(0, H.Notices.Length)
		AssertEqual(1, H.Dialogs.Length)
		AssertContains(H.Dialogs[1].Text, "ama-model", "the confirmation names the selected model")
	} finally _AMA_Close(H)
}
Test("ai-actions: deleting the selected model needs a model and a confirmation", _AMA_DeleteModelRow)
