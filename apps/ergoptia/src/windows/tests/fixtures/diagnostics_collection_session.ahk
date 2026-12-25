; tests/fixtures/diagnostics_collection_session.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Session Fixture
; DESCRIPTION:
; One unstarted collection session whose files live in a private temporary
; folder, with its page messages recorded instead of sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body(D) with one unstarted session whose files live in a private folder.
_HCSB_Session(Body) {
	static Serial := 0
	D := DiagnosticCollectionWindows()
	Root := A_Temp . "\hc-session-" . A_ScriptHwnd . "-" . ++Serial
	D.Directory := Root . "\session"
	D.Archive := D.Directory . ".zip"
	DirCreate(D.Directory)
	Timer := D.CollectionTimer, ExitCallback := D.ExitCallback
	try Body.Call(D)
	finally {
		SetTimer(Timer, 0)
		OnExit(ExitCallback, 0)
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

_HCSB_Progress(D, Changes := 0) {
	Value := Map("schema_version", 1, "session_id", D.Id, "phase", "collecting", "completed", 0,
		"total", D.Contract["checks"].Length, "results", [])
	if Changes is Map
		for Key, Change in Changes
			Value[Key] := Change
	return Value
}

_HCSB_Receipt(D, Name) {
	return JsonParse(FileRead(D.Directory . "\" . Name, "UTF-8"))
}

; Records the collection messages sent to the page while Body runs.
_HCSB_Published(D, Body) {
	global _HC_Collection
	Saved := _HC_Collection, Sent := []
	try {
		_HC_Collection := D
		_HCPW_WithStubs([[_HC_Send, (Epoch, Json) => Sent.Push(JsonParse(Json)["collection"])]], Body)
	} finally _HC_Collection := Saved
	return Sent
}
