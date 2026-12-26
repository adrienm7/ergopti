; tests/unit/settings/ui/paths_editor/test_paths_editor_retention.ahk

; ==============================================================================
; MODULE: Paths Editor Retention Tests
; DESCRIPTION:
; What the folders editor still holds after a launched reload, a teardown or a
; subscription whose window was replaced under it, and what a save message that
; names no logs folder keeps.
;
; FEATURES & RATIONALE:
; 1. The harnesses of the save and teardown tests build every world.
; 2. The reload is replaced by a seam that keeps the owner it borrows.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Save messages ===========
; ====================================
; ====================================

_PER_SaveMessage(LogsMember, Root, Seen) {
	global _PathsFile, _LogsDir, _PathsEdWeb_SessionEpoch
	_LogsDir := Root . "\kept\"
	DirCreate(_LogsDir)
	Json := '{"action":"save","configDir":"' . StrReplace(Root, "\", "/") . '/moved"' . LogsMember . "}"
	_PEB_Post(Json, _PathsEdWeb_SessionEpoch)
	AssertEqual(_PES_Expected(Root, Root . "\moved\", Root . "\kept\"), FileRead(_PathsFile, "UTF-8"),
		"the stored logs folder survives a save that names none")
	AssertEqual(0, Seen.Length)
}
Test("paths editor: a save message without a logs folder keeps the stored one",
	_PES_World.Bind(_PER_SaveMessage.Bind("")))
Test("paths editor: a save message whose logs folder is not text keeps the stored one",
	_PES_World.Bind(_PER_SaveMessage.Bind(',"logsDir":5')))





; ====================================
; ====================================
; ======= 2/ Launched reload =========
; ====================================
; ====================================

; A launched reload keeps the bundle it borrows until the process exits.
_PER_LaunchedReload(Held, BeforeFn, Owner, *) {
	Held.Push(Owner)
	return 1
}

_PER_ReloadKeepsOwner(Root, Seen) {
	global _PathsFile
	Held := [], Seams := _TXM_Seams()
	try {
		Seams.Stub(ReloadPreservingSuspend, _PER_LaunchedReload.Bind(Held))
		AssertEqual(true, _PathsFile_Write(Root . "\moved\", ""))
		Again := ConfigTransitionAcquireLifecycleBundle(_PathsFile, [_PathsFile])
		AssertFalse(ConfigTransitionResultIs(Again, "bundle_acquired"),
			"no other writer enters while the reload is on its way")
	} finally {
		Seams.Restore()
		for Bundle in Held
			_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("paths save: the locator stays owned once the reload is launched",
	_PES_World.Bind(_PER_ReloadKeepsOwner))





; ====================================
; ====================================
; ======= 3/ Teardown ================
; ====================================
; ====================================

class _PER_Subscription {
	__New(Seen) {
		this.Seen := Seen
	}
	__Delete() {
		global _PathsEdWeb_Controller
		this.Seen.Push(IsSet(_PathsEdWeb_Controller))
	}
}

_PER_ReleaseOrder() {
	global _PathsEdWeb_NavSub
	Open := _PET_Open(false)
	Seen := []
	_PathsEdWeb_NavSub := _PER_Subscription(Seen)
	_PathsEdWeb_Close()
	AssertEqual(1, Seen.Length, "the subscription is released by the close")
	AssertFalse(Seen[1], "no published alias of the browser outlives into the unsubscription")
}
Test("paths teardown: a subscription is released only after the browser is unpublished",
	_PET_World.Bind(_PER_ReleaseOrder))

_PER_ReplaceWindow(View, Handler) {
	global _PathsEdWeb_Gui
	_PathsEdWeb_Gui := _PEB_Window()
	return "token"
}

_PER_ReplacedDuringSubscribe() {
	Open := _PET_Open(true)
	Open.View.DefineProp("WebMessageReceived", {Call: _PER_ReplaceWindow})
	AssertFalse(_PathsEdWeb_Subscribe(Open.Host, "message", (*) => 0),
		"a window replaced during the call stops the opening")
	AssertEqual("token", Open.Host.message, "the handle stays on its host to be released")
}
Test("paths teardown: a window replaced during a subscription ends that opening",
	_PET_World.Bind(_PER_ReplacedDuringSubscribe))
