; tests/unit/ai/ui_mutation/test_actions_save.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions configuration save
; DESCRIPTION:
; Every outcome of LLM_Menu_SaveConfig and of the refused-reload recovery.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ================================
; ================================
; ======= 1/ Save Outcomes =======
; ================================
; ================================

_AMA_SaveOpen(Ready := true) {
	global _SaveFullConfigReady, _DriverReady, _LLM_Menu, _Stub_SentText
	H := _AMA_Open("[llm]`nenabled = true`n")
	_SaveFullConfigReady := true
	_DriverReady := Ready
	_LLM_Menu["model"] := "ama-saved-model"
	H.Sent := _Stub_SentText
	_Stub_SentText := []
	_AMA_Forget(H)
	return H
}

_AMA_SaveClose(H) {
	global _Stub_SentText
	_Stub_SentText := H.Sent
	_AMA_Close(H)
}

_AMA_Reloads() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText {
		if Entry.kind == "reload_preserving_suspend"
			Count += 1
	}
	return Count
}

_AMA_SaveWaitsForReadiness() {
	global _SaveFullConfigReady, Features
	for Mode in ["unset", "false"] {
		H := _AMA_SaveOpen()
		try {
			_SaveFullConfigReady := Mode == "unset" ? unset : false
			AssertEqual(true, LLM_Menu_SaveConfig(), Mode)
			AssertEqual("ama-model", Features["llm"]["models"]["ollama"], "nothing is synced before readiness")
			AssertEqual(0, _ConfigFullSaveCoordinator().requested_generation)
		} finally _AMA_SaveClose(H)
	}
}
Test("ai-actions: saving does nothing before the driver can save", _AMA_SaveWaitsForReadiness)

_AMA_SaveWrites() {
	global Features
	H := _AMA_SaveOpen()
	try {
		AssertEqual(true, LLM_Menu_SaveConfig())
		AssertEqual("ama-saved-model", Features["llm"]["models"]["ollama"])
		AssertEqual("ama-saved-model", _AMA_Persisted(H, "llm.models.ollama"))
		AssertEqual(0, _AMA_Logged(H, "was deferred"))
		AssertEqual(0, _AMA_Logged(H, "could not be written"))
		AssertEqual(0, _AMA_Reloads())
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a ready save reaches the file", _AMA_SaveWrites)

_AMA_SaveDefers() {
	global Features
	H := _AMA_SaveOpen(false)
	try {
		AssertEqual(true, LLM_Menu_SaveConfig())
		AssertEqual("ama-saved-model", Features["llm"]["models"]["ollama"])
		AssertEqual(1, _AMA_Logged(H, "save was deferred behind another config.toml transaction"))
		AssertEqual(1, _ConfigFullSaveCoordinator().requested_generation)
		AssertEqual(0, _AMA_Reloads())
		AssertEqual(0, H.Notices.Length)
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a deferred save is accepted and keeps its obligation", _AMA_SaveDefers)

_AMA_SaveRejectedReloads() {
	global _ConfigBootReadFailed
	H := _AMA_SaveOpen()
	try {
		_ConfigBootReadFailed := true
		AssertEqual(false, LLM_Menu_SaveConfig())
		AssertEqual(1, _AMA_Logged(H, "could not be written to config.toml. Reloading"))
		AssertEqual(1, _AMA_Reloads())
		AssertTrue(_ConfigFullSaveCoordinator().reload_required, "disk stays authoritative")
		AssertEqual(1, _ConfigFullSaveCoordinator().settled_generation)
		AssertEqual(0, _AMA_Logged(H, "Reload was refused"))
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a rejected save reloads and reports failure", _AMA_SaveRejectedReloads)

_AMA_RaisingPush(*) {
	throw Error("ama reload boom")
}

_AMA_SaveRefusedReloadRestores() {
	global _ConfigBootReadFailed, _Stub_SentText
	H := _AMA_SaveOpen()
	try {
		_ConfigBootReadFailed := true
		_Stub_SentText := {Push: _AMA_RaisingPush}
		AssertEqual(true, LLM_Menu_SaveConfig(), "the restored obligation is pending again")
		AssertEqual(1, _AMA_Logged(H, "Reload raised after the failed LLM save: ama reload boom."))
		AssertEqual(1, _AMA_Logged(H, "restored as a pending obligation and its retry was re-armed"))
		State := _ConfigFullSaveCoordinator()
		AssertFalse(State.reload_required)
		AssertEqual(1, State.requested_generation)
		AssertEqual(0, State.settled_generation)
		AssertEqual(0, H.Notices.Length)
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a refused reload restores the rejected save", _AMA_SaveRefusedReloadRestores)

_AMA_SaveOlderPendingDefers() {
	global _ConfigBootReadFailed
	H := _AMA_SaveOpen()
	try {
		_ConfigBootReadFailed := true
		State := _AMA_FreshCoordinator()
		State.requested_generation := 1
		State.bound_path := H.Path
		State.bound_path_key := _ConfigWriteLeaseKey(H.Path)
		_ConfigFullSaveCoordinator(State)
		AssertEqual(true, LLM_Menu_SaveConfig())
		AssertEqual(1, _AMA_Logged(H, "coalesced retry retains the current live state"))
		AssertEqual(2, _ConfigFullSaveCoordinator().requested_generation)
		AssertEqual(0, _ConfigFullSaveCoordinator().settled_generation)
		AssertEqual(0, _AMA_Reloads())
		AssertEqual(0, H.Notices.Length)
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a failure behind an older pending save waits for its retry", _AMA_SaveOlderPendingDefers)

; Breaks the coordinator once the save is refused, so no retry can be armed.
_AMA_BreakRetry(H, Line) {
	H.Logs.Push(Line)
	if InStr(Line, "Refusing full-state persistence")
		_ConfigFullSaveCoordinator().timer_armed := 2
}

_AMA_SaveBlockedReports() {
	global _ConfigBootReadFailed
	H := _AMA_SaveOpen()
	try {
		_ConfigBootReadFailed := true
		LoggerSetTestSink(_AMA_BreakRetry.Bind(H))
		AssertEqual(false, LLM_Menu_SaveConfig())
		AssertEqual(1, _AMA_Logged(H, "could not be persisted or safely rejected"))
		AssertEqual(1, _AMA_Logged(H, "Could not persist the LLM configuration save;"))
		AssertEqual(1, H.Notices.Length)
		AssertEqual(0, _AMA_Reloads())
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: a save neither durable nor rejectable is reported", _AMA_SaveBlockedReports)

_AMA_ResumeUnknownGenerationReports() {
	H := _AMA_SaveOpen()
	try {
		AssertEqual(false, _LLM_Menu_ResumeAfterRefusedReload(7))
		AssertEqual(1, _AMA_Logged(H, "could not be restored as a pending obligation"))
		AssertEqual(1, _AMA_Logged(H, "Could not persist the LLM configuration save after a refused Reload;"))
		AssertEqual(1, H.Notices.Length)
		AssertEqual(0, _AMA_Logged(H, "was restored as a pending obligation and its retry"))
	} finally _AMA_SaveClose(H)
}
Test("ai-actions: an unrestorable refused reload is reported", _AMA_ResumeUnknownGenerationReports)
