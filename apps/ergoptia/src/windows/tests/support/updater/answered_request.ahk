; tests/support/updater/answered_request.ahk

; ==============================================================================
; MODULE: Answered Updater Request
; DESCRIPTION:
; A scripted request that also answers its response headers, and a private folder
; for the stored release list, so a fetch neither reads nor writes the user's.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\scripted_request.ahk

; @param Answer {Object} As ScriptedUpdaterRequest, and optionally Headers (a Map)
;   and OnWait, called while the updater waits for the answer.
class AnsweredUpdaterRequest extends ScriptedUpdaterRequest {
	GetResponseHeader(Name) {
		if !this.Answer.HasOwnProp("Headers") || !this.Answer.Headers.Has(Name)
			throw Error("The response has no " . Name . " header.")
		return this.Answer.Headers[Name]
	}

	WaitForResponse(TimeoutSeconds := 0) {
		if this.Answer.HasOwnProp("OnWait")
			this.Answer.OnWait.Call(this)
		return this.Arrives
	}
}

; Runs Fn(Path) as a fresh start whose stored release list would be at Path.
UpdaterListCache_With(Fn) {
	global _UpdaterFetchCache, _UpdaterListCacheDir, _UpdaterListDiskLoaded, _UpdaterListDiskEntry
	static Sequence := 0
	Sequence += 1
	Saved := {Cache: _UpdaterFetchCache, Dir: _UpdaterListCacheDir, Loaded: _UpdaterListDiskLoaded,
		Entry: _UpdaterListDiskEntry}
	Dir := A_Temp . "\updater_list_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Sequence
	try {
		_UpdaterListCacheDir := Dir
		UpdaterListCache_Restart()
		return Fn.Call(_Updater_ListCachePath())
	} finally {
		_UpdaterFetchCache := Saved.Cache, _UpdaterListCacheDir := Saved.Dir
		_UpdaterListDiskLoaded := Saved.Loaded, _UpdaterListDiskEntry := Saved.Entry
		if DirExist(Dir)
			DirDelete(Dir, true)
	}
}

; Forgets what this session read, as a new start does.
UpdaterListCache_Restart() {
	global _UpdaterFetchCache, _UpdaterListDiskLoaded, _UpdaterListDiskEntry
	_UpdaterFetchCache := Map(), _UpdaterListDiskLoaded := false, _UpdaterListDiskEntry := 0
}
